import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/health.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/health/checks.dart';
import 'package:pulsedrive/services/health/demo_drives.dart';
import 'package:pulsedrive/services/health/drive_window.dart';
import 'package:pulsedrive/services/health/fault_patterns.dart';
import 'package:pulsedrive/services/health/health_engine.dart';

final now = DateTime.utc(2027, 4, 20);

DriveData data(
  DemoDrive d,
  int i, {
  TripTag tag = TripTag.normal,
  bool? mil = false,
  List<String> stored = const [],
  List<String> pending = const [],
  bool ambient = true,
}) {
  final samples = [
    for (final s in d.samples)
      if (ambient || s.parameter != ObdParameter.ambient)
        StoredSample(
          pid: s.parameter.pid,
          value: s.value,
          quality: s.status,
          requestedAt: s.requestedAt,
          receivedAt: s.receivedAt,
          latencyMs: s.latencyMs,
        ),
  ];
  return DriveData(
    Trip(
      id: 'trip-${i.toString().padLeft(2, '0')}',
      vehicleId: 'car',
      supportedPids: const [],
      startedAt: d.startedAt,
      endedAt: d.endedAt,
      tzOffsetMin: 300,
      sampleCount: samples.length,
      tag: tag,
      milOn: mil,
      storedCodes: mil == null ? null : stored,
      pendingCodes: mil == null ? null : pending,
      restingVoltageV: d.restingVoltage,
      restingVoltageAt: d.startedAt.subtract(const Duration(seconds: 20)),
    ),
    buildWindows(samples, d.events),
  );
}

List<DriveData> history(DemoFault fault, {int seed = 1, int later = 8}) {
  final drives = demoHistory(fault, now: now, seed: seed, later: later);
  return [for (var i = 0; i < drives.length; i++) data(drives[i], i)];
}

int drive(String id) => int.parse(id.split('-').last);

void main() {
  test('learning: no check before three days, an hour and all conditions', () {
    final all = history(DemoFault.none);
    final two = assess(all.take(3).toList());
    expect(two.results[Check.coolant]!.learnt, isFalse);
    expect(two.coverage[FaultFamily.cooling]!.ready, isFalse);

    final done = assess(all);
    for (final c in Check.values.where((c) => c.perWindow)) {
      expect(done.results[c]!.learnt, isTrue, reason: c.name);
      expect(done.results[c]!.tooVariable, isFalse, reason: c.name);
    }
    expect(done.results[Check.warmUp]!.learnt, isTrue);
    expect(done.results[Check.resting]!.learnt, isTrue);
    expect(done.results[Check.fuelUse]!.learnt, isTrue);
  });

  test('healthy cars raise no alert over 20 different histories', () {
    for (var seed = 1; seed <= 20; seed++) {
      final health = assess(history(DemoFault.none, seed: seed, later: 14));
      expect(
        [for (final r in health.results.values) ...r.alarms.map((a) => a.id)],
        isEmpty,
        reason: 'seed $seed',
      );
    }
  });

  for (final (fault, check, pattern) in [
    (DemoFault.fan, Check.coolant, FaultPattern.fan),
    (DemoFault.thermostat, Check.coolant, FaultPattern.thermostat),
    (DemoFault.alternator, Check.charging, FaultPattern.lowCharging),
    (DemoFault.battery, Check.resting, FaultPattern.weakBattery),
    (DemoFault.vacuumLeak, Check.trim, FaultPattern.vacuumLeak),
    (DemoFault.idle, Check.idle, FaultPattern.highIdle),
  ]) {
    test('${fault.name}: found after several drives, and named', () {
      for (var seed = 1; seed <= 5; seed++) {
        final health = assess(history(fault, seed: seed));
        final result = health.results[check]!;
        final alarm = result.openAlarms.single;
        expect(patternOf(alarm, result), pattern, reason: 'seed $seed');
        // The fault starts on drive 10. One drive must never be enough.
        expect(drive(alarm.raisedBy), greaterThanOrEqualTo(11));
        final other = health.openAlarms.where(
          (a) => a.check.family != check.family,
        );
        expect(other.map((a) => a.id), isEmpty, reason: 'seed $seed');
      }
    });
  }

  test('one bad drive raises nothing; it is only noted (E15-US1-TC2)', () {
    final all = history(DemoFault.none);
    final rough = demoDrive(
      startedAt: now,
      seed: 5,
      outside: 27,
      fault: DemoFault.idle,
      strength: 2,
    );
    final health = assess([...all, data(rough, 90)]);
    final idle = health.results[Check.idle]!;
    expect(idle.alarms, isEmpty);
    expect(idle.events.where((e) => e.tripId == 'trip-90'), isNotEmpty);
  });

  test('a car that arrives with a fault does not learn it (E4-US4)', () {
    final drives = demoHistory(DemoFault.none, now: now);
    CarHealth with_({
      bool? mil = false,
      List<String> stored = const [],
      List<String> pending = const [],
      TripTag tag = TripTag.normal,
    }) => assess([
      for (var i = 0; i < drives.length; i++)
        data(drives[i], i, mil: mil, stored: stored, pending: pending, tag: tag),
    ]);
    for (final (health, why) in [
      (with_(mil: true), TeachBlock.engineLight),
      (with_(mil: null), TeachBlock.notScanned),
      (with_(stored: ['P0480']), TeachBlock.codes),
      (with_(pending: ['P0480']), TeachBlock.codes),
      (with_(tag: TripTag.knownFault), TeachBlock.knownFault),
      (with_(tag: TripTag.test), TeachBlock.test),
    ]) {
      expect(health.results.values.any((r) => r.learnt), isFalse);
      expect(health.blocked.values.toSet(), {why});
      expect(health.coverage[FaultFamily.idle]!.minutes, 0);
    }
  });

  test('pretend drives teach only a pretend car', () {
    final drives = demoHistory(DemoFault.none, now: now);
    final all = [
      for (var i = 0; i < drives.length; i++)
        data(drives[i], i, tag: TripTag.test),
    ];
    expect(assess(all).results[Check.coolant]!.learnt, isFalse);
    expect(assess(all, demo: true).results[Check.coolant]!.learnt, isTrue);
  });

  test('much hotter weather is not judged until it has been learnt '
      '(E4-US3-TC2)', () {
    final all = history(DemoFault.none, later: 0);
    DriveData hot(int i, {double strength = 0}) => data(
      demoDrive(
        startedAt: now.add(Duration(days: i)),
        seed: 300 + i,
        outside: 44,
        ac: true,
        fault: DemoFault.fan,
        strength: strength,
      ),
      50 + i,
    );
    final first = assess([...all, hot(0)]);
    final coolant = first.results[Check.coolant]!;
    expect(coolant.judged['trip-50']!.$1, 0);
    expect(coolant.points.where((p) => p.tripId == 'trip-50'), isEmpty);

    final later = assess([
      ...all,
      for (var i = 0; i < 4; i++) hot(i),
      for (var i = 4; i < 10; i++) hot(i, strength: 1),
    ]);
    final learnt = later.results[Check.coolant]!;
    expect(learnt.baseline!.version, greaterThan(1));
    expect(
      patternOf(learnt.openAlarms.single, learnt),
      FaultPattern.fan,
    );
  });

  test('no outside temperature: heat checks wait, fuel trim still works', () {
    final drives = demoHistory(DemoFault.vacuumLeak, now: now);
    final health = assess([
      for (var i = 0; i < drives.length; i++)
        data(drives[i], i, ambient: false),
    ]);
    for (final c in [Check.coolant, Check.charging, Check.idle]) {
      expect(health.results[c]!.noAmbient, isTrue);
      expect(health.results[c]!.learnt, isFalse);
    }
    expect(health.results[Check.trim]!.openAlarms, hasLength(1));
  });

  test('sensitivity changes future alerts only (E4-US7)', () {
    final all = history(DemoFault.fan);
    CarHealth at(Sensitivity s, DateTime from) =>
        assess(all, settings: HealthSettings(sensitivity: [(from, s)]));
    int raised(CarHealth h) =>
        drive(h.results[Check.coolant]!.alarms.first.raisedBy);
    final start = DateTime.utc(2027);
    final normal = raised(assess(all));
    expect(raised(at(Sensitivity.high, start)), lessThan(normal));
    expect(raised(at(Sensitivity.low, start)), greaterThan(normal));
    expect(raised(at(Sensitivity.low, now)), normal);
  });

  test('after a repair the family learns afresh (E4-US6)', () {
    final faulty = history(DemoFault.fan);
    final repaired = now;
    final after = [
      for (var i = 0; i < 8; i++)
        data(
          demoDrive(
            startedAt: now.add(Duration(hours: 12 * i)),
            seed: 700 + i,
            outside: 28,
          ),
          40 + i,
        ),
    ];
    final health = assess(
      [...faulty, ...after],
      settings: HealthSettings(relearn: {FaultFamily.cooling: repaired}),
    );
    final coolant = health.results[Check.coolant]!;
    expect(coolant.openAlarms, isEmpty);
    expect(
      coolant.baseline!.windows.every((w) => drive(w.tripId) >= 40),
      isTrue,
    );
    expect(health.results[Check.idle]!.baseline!.windows, isNotEmpty);
  });

  test('an alert closes when three drives are normal again', () {
    final faulty = history(DemoFault.fan);
    final after = [
      for (var i = 0; i < 4; i++)
        data(
          demoDrive(
            startedAt: now.add(Duration(hours: 12 * i)),
            seed: 900 + i,
            outside: 28,
          ),
          40 + i,
        ),
    ];
    final coolant = assess([...faulty, ...after]).results[Check.coolant]!;
    expect(coolant.alarms, hasLength(1));
    expect(coolant.openAlarms, isEmpty);
  });
}
