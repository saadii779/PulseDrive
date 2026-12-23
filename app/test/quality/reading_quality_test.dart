import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/quality/reading_quality.dart';
import 'package:pulsedrive/services/quality/reading_rules.dart';

final t0 = DateTime.utc(2026, 12, 11, 8);

StoredSample s(
  ObdParameter p,
  double secs,
  double? value, {
  ObdSampleStatus quality = ObdSampleStatus.valid,
}) {
  final at = t0.add(Duration(milliseconds: (secs * 1000).round()));
  return StoredSample(
    pid: p.pid,
    value: value,
    quality: quality,
    requestedAt: at,
    receivedAt: at,
    latencyMs: 40,
  );
}

List<StoredSample> series(
  ObdParameter p,
  List<double> values, {
  double every = 1,
}) => [for (var i = 0; i < values.length; i++) s(p, i * every, values[i])];

void main() {
  test('sensor default -40 °C coolant is suspicious', () {
    final q = SignalQuality.of(
      ObdParameter.coolant,
      series(ObdParameter.coolant, [80, 81, -40, 82, 82], every: 2),
    );
    expect(q.marks[2], ReadingMark.suspicious);
    expect(q.suspiciousCount, 1);
    expect(q.needsLook, isTrue);
  });

  test('an isolated rpm spike is suspicious, a ramp is not', () {
    final spike = SignalQuality.of(
      ObdParameter.rpm,
      series(ObdParameter.rpm, [800, 810, 7000, 820, 815], every: 0.3),
    );
    expect(spike.marks, [
      ReadingMark.ok,
      ReadingMark.ok,
      ReadingMark.suspicious,
      ReadingMark.ok,
      ReadingMark.ok,
    ]);
    final ramp = SignalQuality.of(
      ObdParameter.rpm,
      series(ObdParameter.rpm, [800, 3000, 5000, 5200], every: 0.3),
    );
    expect(ramp.suspiciousCount, 0);
  });

  test('a spike at the first reading has no neighbour and is not marked', () {
    final q = SignalQuality.of(
      ObdParameter.rpm,
      series(ObdParameter.rpm, [7000, 800, 810], every: 0.3),
    );
    expect(q.suspiciousCount, 0);
  });

  test('a signal read every 10 s is one unbroken segment', () {
    final q = SignalQuality.of(
      ObdParameter.ambient,
      series(ObdParameter.ambient, [20, 20, 21, 21, 21, 22], every: 10),
    );
    expect(q.segments, hasLength(1));
    expect(q.medianInterval, const Duration(seconds: 10));
    expect(q.needsLook, isFalse);
  });

  test('a 20 s hole in a 1 s signal breaks the line', () {
    final samples = [
      for (var i = 0; i < 5; i++) s(ObdParameter.speed, i.toDouble(), 30),
      for (var i = 25; i < 30; i++) s(ObdParameter.speed, i.toDouble(), 30),
    ];
    final q = SignalQuality.of(ObdParameter.speed, samples);
    expect(q.segments.map((g) => g.length), [5, 5]);
    expect(q.longestGap, const Duration(seconds: 21));
  });

  test('a recorder gap and an invalid reading break the line', () {
    final samples = [
      s(ObdParameter.speed, 0, 30),
      s(ObdParameter.speed, 1, 30),
      s(ObdParameter.speed, 2, null, quality: ObdSampleStatus.noData),
      s(ObdParameter.speed, 3, 30),
      s(ObdParameter.speed, 4, 30),
      s(ObdParameter.speed, 5, 30),
    ];
    final gap = (
      t0.add(const Duration(milliseconds: 4200)),
      t0.add(const Duration(milliseconds: 4800)),
    );
    final q = SignalQuality.of(ObdParameter.speed, samples, gaps: [gap]);
    expect(q.segments, [
      [0, 1],
      [3, 4],
      [5],
    ]);
    expect(q.noDataCount, 1);
  });

  test('empty and single-reading signals do not crash', () {
    final empty = SignalQuality.of(ObdParameter.maf, const []);
    expect(empty.validCount, 0);
    expect(empty.medianInterval, isNull);
    expect(empty.needsLook, isTrue);
    final one = SignalQuality.of(ObdParameter.maf, [
      s(ObdParameter.maf, 0, 3.2),
    ]);
    expect(one.segments, [
      [0],
    ]);
    expect(one.longestGap, isNull);
  });

  test('mostly "no data" needs a look', () {
    final samples = [
      for (var i = 0; i < 10; i++)
        s(
          ObdParameter.intake,
          i.toDouble(),
          i < 3 ? 30 : null,
          quality: i < 3 ? ObdSampleStatus.valid : ObdSampleStatus.noData,
        ),
    ];
    expect(SignalQuality.of(ObdParameter.intake, samples).needsLook, isTrue);
  });

  test('fuel system codes outside the standard set are suspicious', () {
    final q = SignalQuality.of(
      ObdParameter.fuelSystem,
      series(ObdParameter.fuelSystem, [1, 2, 3, 2], every: 10),
    );
    expect(q.marks[2], ReadingMark.suspicious);
  });

  test('trip quality counts the signals that need a look', () {
    final trip = TripQuality({
      ObdParameter.coolant: SignalQuality.of(
        ObdParameter.coolant,
        series(ObdParameter.coolant, [80, 215, 81], every: 2),
      ),
      ObdParameter.speed: SignalQuality.of(
        ObdParameter.speed,
        series(ObdParameter.speed, [10, 11, 12]),
      ),
    });
    expect(trip.needsLook, 1);
  });

  test('Dart rules match ml/reading_rules.json', () {
    final file = File('../ml/reading_rules.json');
    final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    final fromJson = (json['rules'] as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, ReadingRule.fromJson(v as Map<String, dynamic>)),
    );
    expect({
      for (final e in readingRules.entries) e.key.name: e.value,
    }, fromJson);
  });
}
