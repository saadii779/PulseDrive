import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/services/driving/driving_state.dart';

final fixture = jsonDecode(
  File('../ml/tests/fixtures/driving_state_cases.json').readAsStringSync(),
) as Map<String, dynamic>;
final t0 = DateTime.parse(fixture['t0'] as String).toUtc();

ObdSample reading(
  ObdParameter p,
  DateTime at,
  double? value, [
  ObdSampleStatus status = ObdSampleStatus.valid,
]) => ObdSample(
  parameter: p,
  value: value,
  status: status,
  requestedAt: at,
  receivedAt: at,
  latencyMs: 30,
  source: '7E8',
);

ObdSample fromFixture(Map<String, dynamic> row) => reading(
  ObdParameter.values.byName(row['name'] as String),
  t0.add(Duration(milliseconds: row['t_ms'] as int)),
  (row['value'] as num?)?.toDouble(),
  row['quality'] == 'valid' ? ObdSampleStatus.valid : ObdSampleStatus.noData,
);

DateTime ms(int value) => t0.add(Duration(milliseconds: value));

void main() {
  test('the tracker reproduces training windows and states exactly', () {
    final tracker = DrivingStateTracker()..restart(t0);
    final gap = (fixture['gaps'] as List).first as List;
    var gapStarted = false, gapEnded = false;
    final windows = <StateWindow>[];
    for (final row
        in (fixture['samples'] as List).cast<Map<String, dynamic>>()) {
      final t = row['t_ms'] as int;
      if (!gapStarted && t >= (gap[0] as int)) {
        tracker.gapStart(ms(gap[0] as int));
        gapStarted = true;
      }
      if (!gapEnded && t >= (gap[1] as int)) {
        tracker.gapEnd(ms(gap[1] as int));
        gapEnded = true;
      }
      final closed = tracker.add(fromFixture(row));
      if (closed != null) windows.add(closed);
    }
    final last = tracker.close();
    if (last != null) windows.add(last);

    final expected = (fixture['windows'] as List).cast<Map<String, dynamic>>();
    expect(windows.map((w) => w.start), [
      for (final w in expected) ms(w['start_ms'] as int),
    ]);
    for (var i = 0; i < expected.length; i++) {
      final e = expected[i];
      final w = windows[i];
      for (final (name, got) in [
        ('speed', w.speed),
        ('rpm', w.rpm),
        ('load', w.load),
        ('throttle', w.throttle),
      ]) {
        final want = (e[name] as num?)?.toDouble();
        if (want == null) {
          expect(got, isNull, reason: '$name at ${e['start_ms']}');
        } else {
          expect(got, closeTo(want, 1e-9), reason: '$name at ${e['start_ms']}');
        }
      }
      expect(w.state.id, e['state'], reason: 'state at ${e['start_ms']}');
    }
  });

  test('reading until the first window closes, then the state', () {
    final tracker = DrivingStateTracker()..restart(t0);
    expect(tracker.snapshot(t0).state, DrivingState.reading);
    tracker.add(reading(ObdParameter.speed, ms(0), 0));
    tracker.add(reading(ObdParameter.rpm, ms(500), 780));
    expect(tracker.snapshot(ms(600)).state, DrivingState.reading);
    tracker.add(reading(ObdParameter.rpm, ms(5100), 790));
    final snap = tracker.snapshot(ms(5200));
    expect(snap.state, DrivingState.idling);
    expect(snap.window!.rpm, 780);
  });

  test('ten seconds without a reading shows no data, not an old state', () {
    final tracker = DrivingStateTracker()..restart(t0);
    tracker.add(reading(ObdParameter.speed, ms(0), 40));
    tracker.add(reading(ObdParameter.rpm, ms(100), 1900));
    tracker.add(reading(ObdParameter.speed, ms(5000), 41));
    expect(tracker.snapshot(ms(9000)).state, DrivingState.cityCruising);
    expect(tracker.snapshot(ms(15001)).state, DrivingState.noData);
  });

  test('restart forgets the previous state (hysteresis starts fresh)', () {
    final tracker = DrivingStateTracker()..restart(t0);
    // 78 km/h right after highway would stay highway; from a fresh start it is city.
    tracker.add(reading(ObdParameter.speed, ms(0), 90));
    tracker.add(reading(ObdParameter.rpm, ms(10), 3000));
    tracker.add(reading(ObdParameter.speed, ms(5000), 90));
    tracker.add(reading(ObdParameter.rpm, ms(5010), 3000));
    tracker.add(reading(ObdParameter.speed, ms(10000), 90));
    expect(tracker.latest!.state, DrivingState.highwayCruising);
    tracker.restart(ms(20000));
    tracker.add(reading(ObdParameter.speed, ms(20000), 78));
    tracker.add(reading(ObdParameter.rpm, ms(20010), 2800));
    final w = tracker.add(reading(ObdParameter.speed, ms(25000), 78));
    expect(w!.state, DrivingState.cityCruising);
  });

  test('acceleration is right for windows under a second', () {
    final tracker = DrivingStateTracker(
      width: const Duration(milliseconds: 400),
    )..restart(t0);
    final windows = <StateWindow>[];
    for (var i = 0; i < 6; i++) {
      final at = ms(i * 200);
      for (final r in [
        reading(ObdParameter.rpm, at, 1500),
        reading(ObdParameter.speed, at, i < 2 ? 36 : 39.6),
      ]) {
        final w = tracker.add(r);
        if (w != null) windows.add(w);
      }
    }
    // 36 → 39.6 km/h is +1 m/s over 0.4 s = +2.5 m/s².
    expect(windows[1].acceleration, closeTo(2.5, 1e-9));
  });

  test('labels and passenger choices', () {
    expect(DrivingState.cityCruising.label, 'City');
    expect(DrivingState.decelerating.label, 'Braking');
    expect(DrivingState.passengerChoices, hasLength(7));
    expect(
      DrivingState.fromId('highwayCruising'),
      DrivingState.highwayCruising,
    );
    expect(DrivingState.fromId('nonsense'), isNull);
  });

  test('windows are the same live as from the saved milliseconds', () {
    // 4999.4 ms apart, but saved as 0 and 5000 ms: the next window.
    final first = t0.add(const Duration(microseconds: 900));
    final tracker = DrivingStateTracker()..restart(first);
    tracker.add(reading(ObdParameter.speed, first, 0));
    tracker.add(reading(ObdParameter.rpm, first, 780));
    final closed = tracker.add(
      reading(
        ObdParameter.rpm,
        t0.add(const Duration(microseconds: 5000300)),
        790,
      ),
    );
    expect(closed?.rpm, 780);
  });
}
