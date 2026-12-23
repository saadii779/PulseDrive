import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/quality/plot_points.dart';
import 'package:pulsedrive/services/quality/reading_quality.dart';

final t0 = DateTime.utc(2026, 12, 11, 8);

StoredSample s(
  double secs,
  double? value, {
  ObdSampleStatus quality = ObdSampleStatus.valid,
}) {
  final at = t0.add(Duration(microseconds: (secs * 1e6).round()));
  return StoredSample(
    pid: ObdParameter.speed.pid,
    value: value,
    quality: quality,
    requestedAt: at,
    receivedAt: at,
    latencyMs: 30,
  );
}

DateTime at(double secs) =>
    t0.add(Duration(microseconds: (secs * 1e6).round()));

void main() {
  test(
    '10 000 readings thin to at most 4 per bucket and keep the extremes',
    () {
      final samples = [
        for (var i = 0; i < 10000; i++)
          s(i * 0.2, i == 6123 ? 140 : 60 + (i % 7)),
      ];
      final q = SignalQuality.of(ObdParameter.speed, samples);
      final out = plotSegments(samples, q, at(0), at(2000));
      final points = out.expand((g) => g).toList();
      expect(points.length, lessThanOrEqualTo(4 * 300));
      expect(points.map((p) => p.value), contains(140));
      expect(points.map((p) => p.value).reduce((a, b) => a < b ? a : b), 60);
      expect(points.first.index, 0);
      expect(points.last.index, 9999);
    },
  );

  test('a window of 600 readings or fewer returns every reading', () {
    final samples = [for (var i = 0; i < 2000; i++) s(i * 0.5, 50)];
    final q = SignalQuality.of(ObdParameter.speed, samples);
    final out = plotSegments(samples, q, at(100), at(399.9));
    expect(out.expand((g) => g).length, 600);
  });

  test('no thinned segment spans a break', () {
    final samples = [
      for (var i = 0; i < 3000; i++) s(i * 0.5, 50),
      for (var i = 0; i < 3000; i++) s(1600 + i * 0.5, 50),
    ];
    final q = SignalQuality.of(ObdParameter.speed, samples);
    final out = plotSegments(samples, q, at(0), at(3200));
    expect(out, hasLength(2));
    expect(out[0].last.at.isBefore(at(1500)), isTrue);
    expect(out[1].first.at.isAfter(at(1599)), isTrue);
  });

  test('readings outside the window are left out, marks are listed', () {
    final samples = [
      s(0, 40),
      s(1, 41),
      s(2, null, quality: ObdSampleStatus.noData),
      s(3, 42),
      s(9, 43),
    ];
    final q = SignalQuality.of(ObdParameter.speed, samples);
    final out = plotSegments(samples, q, at(0.5), at(5));
    expect(out.expand((g) => g).map((p) => p.index), [1, 3]);
    final marks = plotMarks(samples, q, at(0.5), at(5));
    expect(marks.map((p) => (p.index, p.mark)), [(2, ReadingMark.noData)]);
  });

  test('suspicious readings survive thinning with their mark', () {
    final samples = [
      for (var i = 0; i < 5000; i++) s(i * 0.3, i == 2500 ? 245 : 60.0),
    ];
    // 245 km/h is legal, so make it a spike the rule catches.
    final q = SignalQuality.of(ObdParameter.speed, samples);
    final points = plotSegments(samples, q, at(0), at(1500)).expand((g) => g);
    final spike = points.firstWhere((p) => p.index == 2500);
    expect(spike.mark, ReadingMark.suspicious);
  });
}
