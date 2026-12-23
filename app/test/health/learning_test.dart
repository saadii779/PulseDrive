import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/health.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/health/checks.dart';
import 'package:pulsedrive/services/health/demo_drives.dart';
import 'package:pulsedrive/services/health/drive_window.dart';
import 'package:pulsedrive/services/health/learning.dart';

final first = DateTime.utc(2027, 4, 1);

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
      id: 'trip-$i',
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

final drives = [
  for (var i = 0; i < 12; i++) data(demoCarDrive(i, first: first), i),
];

/// A drive on a later day, in weather of our choice.
DriveData later(int i, {double outside = 30, bool ac = true}) => data(
  demoDrive(
    startedAt: first.add(Duration(days: 10 + i, hours: 5)),
    seed: 400 + i,
    outside: outside,
    ac: ac,
  ),
  100 + i,
);

void main() {
  test('nothing is learnt before three days, an hour and every kind of '
      'driving (E4-US1)', () {
    final four = learnCar(drives.take(4).toList());
    expect(four.checks.values.any((c) => c.learnt), isFalse);
    final seen = four.coverage[FaultFamily.cooling]!;
    expect(seen.days, hasLength(2));
    expect(seen.ready, isFalse);
    expect(seen.fraction, closeTo((2 / 3 + 4) / 5, .001));

    final all = learnCar(drives);
    for (final c in Check.values) {
      expect(all.checks[c]!.learnt, isTrue, reason: c.name);
    }
    expect(all.coverage[FaultFamily.cooling]!.fraction, 1);
  });

  test(
    'days and minutes alone are not enough: highway driving is needed too',
    () {
      final cars = [
        for (final d in drives)
          DriveData(d.trip, [
            for (final w in d.windows)
              if ((w[Signal.speed] ?? 0) < 60) w,
          ]),
      ];
      final learnt = learnCar(cars);
      expect(learnt.coverage[FaultFamily.idle]!.enoughHighway, isFalse);
      expect(learnt.main(FaultFamily.idle).learnt, isFalse);
    },
  );

  test('normal follows the conditions, not one number', () {
    final idle = learnCar(drives).checks[Check.idle]!.baseline!;
    final off = idle.normalFor(ac: AcState.off, ambient: 27)!;
    final on = idle.normalFor(ac: AcState.on, ambient: 33)!;
    // The pretend car idles at 760 rpm, and 70 higher with the AC on.
    expect(off.middle, closeTo(760, 15));
    expect(on.middle, closeTo(830, 15));
    expect(off.high, lessThan(on.middle));
    expect(off.low, lessThan(off.middle));
  });

  test('conditions the car was not driven in have no normal', () {
    final idle = learnCar(drives).checks[Check.idle]!.baseline!;
    expect(idle.normalFor(ac: AcState.on, ambient: 45), isNull);
    expect(idle.normalFor(ac: AcState.off, ambient: null), isNull);
    expect(idle.normalFor(ac: AcState.unknown, ambient: 27), isNull);
  });

  test('a fuel correction needs neither AC nor weather', () {
    final trim = learnCar(drives).checks[Check.trim]!.baseline!;
    expect(trim.normalFor(pace: Pace.highway), isNotNull);
  });

  test('a car that arrives with a fault does not teach it (E4-US4)', () {
    CarLearning with_({
      bool? mil = false,
      List<String> stored = const [],
      List<String> pending = const [],
      TripTag tag = TripTag.normal,
    }) => learnCar([
      for (var i = 0; i < 12; i++)
        data(
          demoCarDrive(i, first: first),
          i,
          mil: mil,
          stored: stored,
          pending: pending,
          tag: tag,
        ),
    ]);
    for (final (learnt, why) in [
      (with_(mil: true), TeachBlock.engineLight),
      (with_(mil: null), TeachBlock.notScanned),
      (with_(stored: ['P0480']), TeachBlock.codes),
      (with_(pending: ['P0480']), TeachBlock.codes),
      (with_(tag: TripTag.knownFault), TeachBlock.knownFault),
      (with_(tag: TripTag.test), TeachBlock.test),
    ]) {
      expect(learnt.checks.values.any((r) => r.learnt), isFalse);
      expect(learnt.blocked.values.toSet(), {why});
      expect(learnt.coverage[FaultFamily.idle]!.minutes, 0);
    }
  });

  test('short and patchy drives do not teach', () {
    final d = drives.first;
    final short = DriveData(d.trip, d.windows.take(40).toList());
    expect(teachBlock(short), TeachBlock.short);
    final patchy = DriveData(d.trip, [
      for (var i = 0; i < d.windows.length; i++)
        if (i % 3 != 0) d.windows[i],
    ]);
    expect(teachBlock(patchy), TeachBlock.patchy);
    expect(teachBlock(d), isNull);
  });

  test('pretend drives teach only a pretend car', () {
    final tests = [
      for (var i = 0; i < 12; i++)
        data(demoCarDrive(i, first: first), i, tag: TripTag.test),
    ];
    expect(learnCar(tests).main(FaultFamily.cooling).learnt, isFalse);
    expect(
      learnCar(tests, demo: true).main(FaultFamily.cooling).learnt,
      isTrue,
    );
  });

  test('new weather makes a new version; known weather stays as learnt', () {
    final before = learnCar(drives).checks[Check.coolant]!.baseline!;
    final same = learnCar([
      ...drives,
      for (var i = 0; i < 4; i++) later(i, outside: 33),
    ]).checks[Check.coolant]!.baseline!;
    expect(same.version, before.version);
    expect(same.toJson(), before.toJson());

    final hot = learnCar([
      ...drives,
      for (var i = 0; i < 4; i++) later(i, outside: 44),
    ]).checks[Check.coolant]!.baseline!;
    expect(hot.version, greaterThan(before.version));
    expect(
      before.normalFor(pace: Pace.highway, ac: AcState.on, ambient: 44),
      isNull,
    );
    expect(
      hot.normalFor(pace: Pace.highway, ac: AcState.on, ambient: 44),
      isNotNull,
    );
  });

  test('no outside temperature: heat checks wait, fuel trim still learns', () {
    final learnt = learnCar([
      for (var i = 0; i < 12; i++)
        data(demoCarDrive(i, first: first), i, ambient: false),
    ]);
    for (final c in [Check.coolant, Check.charging, Check.idle]) {
      expect(learnt.checks[c]!.noAmbient, isTrue, reason: c.name);
      expect(learnt.checks[c]!.learnt, isFalse, reason: c.name);
    }
    expect(learnt.checks[Check.trim]!.learnt, isTrue);
  });

  test('after a repair one family learns afresh (E4-US6)', () {
    final repaired = drives[8].trip.startedAt;
    final learnt = learnCar(drives, relearn: {FaultFamily.cooling: repaired});
    expect(learnt.checks[Check.coolant]!.learnt, isFalse);
    expect(learnt.coverage[FaultFamily.cooling]!.days, hasLength(2));
    expect(learnt.checks[Check.idle]!.learnt, isTrue);
  });

  test('battery at rest counts once a day, after four hours parked', () {
    final resting = learnCar(drives).checks[Check.resting]!;
    // Six days; before the first drive nobody knows how long the car stood, so
    // that day's afternoon drive counts instead.
    expect(resting.values, hasLength(6));
    expect(resting.normal, closeTo(12.6, .05));
  });

  test('one number per drive: only the first ten healthy drives', () {
    final many = [...drives, for (var i = 0; i < 4; i++) later(i)];
    expect(learnCar(many).checks[Check.fuelUse]!.values, hasLength(10));
  });
}
