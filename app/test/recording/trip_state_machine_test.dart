import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/recording/trip_state_machine.dart';

final t0 = DateTime.utc(2026, 12, 10, 8);
DateTime at(num seconds) =>
    t0.add(Duration(milliseconds: (seconds * 1000).round()));

ObdSample reading(
  ObdParameter p,
  double? value,
  DateTime t, {
  ObdSampleStatus status = ObdSampleStatus.valid,
}) => ObdSample(
  parameter: p,
  value: value,
  status: status,
  requestedAt: t.subtract(const Duration(milliseconds: 50)),
  receivedAt: t,
  latencyMs: 50,
  source: '7E8',
);

ObdSample rpm(double v, DateTime t) => reading(ObdParameter.rpm, v, t);
ObdSample other(ObdParameter p, DateTime t) => reading(p, 80, t);

/// Feeds samples and returns every action produced.
List<TripAction> feed(TripStateMachine m, Iterable<ObdSample> samples) => [
  for (final s in samples) ...m.onSample(s),
];

/// A machine with the ECU awake that has just started a trip at t0.
TripStateMachine recordingMachine() {
  final m = TripStateMachine()..onLink(LinkState.ecuAwake, t0);
  feed(m, [rpm(800, at(0)), rpm(800, at(1)), rpm(800, at(2))]);
  expect(m.phase, TripPhase.recording);
  return m;
}

void main() {
  test('three readings over 400 start a trip at the first one', () {
    final m = TripStateMachine()..onLink(LinkState.ecuAwake, t0);
    final actions = feed(m, [
      rpm(500, at(0)),
      rpm(600, at(1)),
      rpm(700, at(2)),
    ]);
    final starts = actions.whereType<StartTrip>().toList();
    expect(starts, hasLength(1));
    expect(starts.single.at, rpm(500, at(0)).requestedAt);
    expect(m.phase, TripPhase.recording);
  });

  test('a low reading resets the count', () {
    final m = TripStateMachine()..onLink(LinkState.ecuAwake, t0);
    final actions = feed(m, [
      rpm(500, at(0)),
      rpm(300, at(1)),
      rpm(500, at(2)),
      rpm(600, at(3)),
    ]);
    expect(actions.whereType<StartTrip>(), isEmpty);
    expect(m.onSample(rpm(700, at(4))).whereType<StartTrip>(), hasLength(1));
  });

  test('other parameters do not reset the count', () {
    final m = TripStateMachine()..onLink(LinkState.ecuAwake, t0);
    final actions = feed(m, [
      rpm(500, at(0)),
      other(ObdParameter.coolant, at(0.5)),
      rpm(500, at(1)),
      other(ObdParameter.speed, at(1.5)),
      rpm(500, at(2)),
    ]);
    expect(actions.whereType<StartTrip>(), hasLength(1));
  });

  test('pre-roll keeps only the last 10 s', () {
    final m = TripStateMachine()..onLink(LinkState.ecuAwake, t0);
    feed(m, [for (var i = 0; i < 30; i++) other(ObdParameter.coolant, at(i))]);
    final start = feed(m, [
      rpm(800, at(30)),
      rpm(800, at(31)),
      rpm(800, at(32)),
    ]).whereType<StartTrip>().single;
    final cutoff = start.at.subtract(const Duration(seconds: 10));
    expect(start.preRoll.every((s) => !s.receivedAt.isBefore(cutoff)), isTrue);
    expect(
      start.preRoll.where((s) => s.parameter == ObdParameter.rpm),
      hasLength(3),
    );
    expect(start.preRoll.length, greaterThan(3));
  });

  test('pre-roll buffer stays bounded', () {
    final m = TripStateMachine()..onLink(LinkState.ecuAwake, t0);
    feed(m, [
      for (var i = 0; i < 1000; i++) other(ObdParameter.coolant, at(i / 10)),
    ]);
    // 10 readings a second: the last 10 s hold at most 101 samples.
    expect(m.bufferLength, lessThanOrEqualTo(101));
  });

  test('rpm 0 for 20 s stops with engineOff', () {
    final m = recordingMachine();
    m.onSample(rpm(750, at(10)));
    m.onSample(rpm(0, at(11)));
    expect(m.onTick(at(10 + 19)), isEmpty);
    final stop = m.onTick(at(10 + 20)).whereType<StopTrip>().single;
    expect(stop.reason, TripEndReason.engineOff);
    expect(stop.at, at(30));
    expect(m.phase, TripPhase.idle);
  });

  test('samples while recording are recorded', () {
    final m = recordingMachine();
    final actions = m.onSample(other(ObdParameter.coolant, at(3)));
    expect(actions.single, isA<RecordSample>());
  });

  test('ecu asleep counts toward the stop', () {
    final m = recordingMachine();
    m.onLink(LinkState.ecuAsleep, at(3));
    expect(m.onTick(at(2 + 19)), isEmpty);
    expect(
      m.onTick(at(2 + 20)).whereType<StopTrip>().single.reason,
      TripEndReason.engineOff,
    );
  });

  test('adapter lost emits gap and recovers within 3 min', () {
    final m = recordingMachine();
    final lost = m.onLink(LinkState.adapterLost, at(5));
    expect(lost.single, isA<GapStart>());
    expect(m.onTick(at(40)), isEmpty, reason: 'no engine-off stop while lost');
    final back = m.onLink(LinkState.ecuAwake, at(65));
    expect(back.single, isA<GapEnd>());
    expect((back.single as GapEnd).at, at(65));
    expect(m.onTick(at(75)), isEmpty, reason: 'grace period after reconnect');
    expect(m.phase, TripPhase.recording);
  });

  test('adapter lost for 3 min stops at the loss time', () {
    final m = recordingMachine();
    m.onLink(LinkState.adapterLost, at(5));
    expect(m.onTick(at(5 + 179)), isEmpty);
    final stop = m.onTick(at(5 + 180)).whereType<StopTrip>().single;
    expect(stop.reason, TripEndReason.adapterLost);
    expect(stop.at, at(5));
  });

  test('closed after adapterLost stops as adapterLost', () {
    final m = recordingMachine();
    m.onLink(LinkState.adapterLost, at(5));
    final stop = m
        .onLink(LinkState.closed, at(60))
        .whereType<StopTrip>()
        .single;
    expect(stop.reason, TripEndReason.adapterLost);
    expect(stop.at, at(5));
  });

  test('closed otherwise stops as user', () {
    final m = recordingMachine();
    final stop = m.onLink(LinkState.closed, at(9)).whereType<StopTrip>().single;
    expect(stop.reason, TripEndReason.user);
    expect(stop.at, at(9));
    expect(m.phase, TripPhase.idle);
  });

  test('user stop waits for engine stop before auto-start', () {
    final m = recordingMachine();
    final stop = m.stopByUser(at(5)).whereType<StopTrip>().single;
    expect(stop.reason, TripEndReason.user);
    expect(m.phase, TripPhase.waitingForEngineStop);
    final more = feed(m, [rpm(800, at(6)), rpm(800, at(7)), rpm(800, at(8))]);
    expect(more.whereType<StartTrip>(), isEmpty);
    m.onSample(rpm(0, at(9)));
    expect(m.phase, TripPhase.idle);
    final again = feed(m, [
      rpm(800, at(20)),
      rpm(800, at(21)),
      rpm(800, at(22)),
    ]);
    expect(again.whereType<StartTrip>(), hasLength(1));
  });

  test('allowStart false blocks start until set true', () {
    final m = TripStateMachine()
      ..onLink(LinkState.ecuAwake, t0)
      ..allowStart = false;
    final blocked = feed(m, [
      rpm(800, at(0)),
      rpm(800, at(1)),
      rpm(800, at(2)),
    ]);
    expect(blocked.whereType<StartTrip>(), isEmpty);
    m.allowStart = true;
    expect(m.onSample(rpm(800, at(3))).whereType<StartTrip>(), hasLength(1));
  });
}
