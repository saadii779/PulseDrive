import 'dart:math' as math;

import '../../models/health.dart';
import '../../models/trip.dart';
import '../driving/driving_state.dart';
import 'baseline.dart';
import 'checks.dart';
import 'condition_model.dart';
import 'drive_measures.dart';
import 'drive_window.dart';

/// One finished drive as learning sees it.
class DriveData {
  DriveData(this.trip, this.windows);
  final Trip trip;
  final List<DriveWindow> windows;

  /// The calendar day where the car was.
  late final String day = trip.localStart.toIso8601String().substring(0, 10);

  late final int runningWindows = windows.where((w) => w.running).length;

  late final int _usable = windows
      .where(
        (w) =>
            w.running &&
            w[Signal.rpm] != null &&
            w[Signal.speed] != null &&
            w[Signal.load] != null &&
            w[Signal.coolant] != null,
      )
      .length;

  /// Share of the drive with the readings every check needs. Time lost to
  /// Bluetooth gaps counts against it.
  double get usableShare {
    if (windows.isEmpty) return 0;
    final span =
        windows.last.start.difference(windows.first.start).inSeconds ~/
            DriveWindow.width.inSeconds +
        1;
    final off = windows.where((w) => !w.running).length;
    return span <= off ? 0 : _usable / (span - off);
  }

  double get usableMinutes => _usable * DriveWindow.width.inSeconds / 60;

  /// Five minutes of running engine.
  bool get longEnough => runningWindows >= 60;
}

/// Why a drive may not teach what is normal (E4-US4).
enum TeachBlock {
  test(Bi('marked as a test', 'ٹیسٹ نشان زد ہے')),
  knownFault(Bi('marked as a known fault', 'خرابی والا سفر نشان زد ہے')),
  engineLight(Bi('the engine light was on', 'انجن لائٹ جل رہی تھی')),
  codes(Bi('the car had trouble codes', 'گاڑی میں خرابی کے کوڈ موجود تھے')),
  notScanned(
    Bi('the engine light could not be read', 'انجن لائٹ پڑھی نہیں جا سکی'),
  ),
  short(Bi('under five minutes', 'پانچ منٹ سے کم سفر')),
  patchy(Bi('too many readings were missing', 'بہت سی ریڈنگز غائب تھیں'));

  const TeachBlock(this.reason);
  final Bi reason;
}

/// [demo]: the car itself is a pretend one, so its pretend drives may teach it.
/// They never teach a real car.
TeachBlock? teachBlock(DriveData drive, {bool demo = false}) {
  final t = drive.trip;
  if (t.tag == TripTag.test && !demo) return TeachBlock.test;
  if (t.tag == TripTag.knownFault) return TeachBlock.knownFault;
  if (t.milOn == null) return TeachBlock.notScanned;
  if (t.milOn!) return TeachBlock.engineLight;
  if ((t.storedCodes ?? const []).isNotEmpty ||
      (t.pendingCodes ?? const []).isNotEmpty) {
    return TeachBlock.codes;
  }
  if (!drive.longEnough) return TeachBlock.short;
  if (drive.usableShare < .8) return TeachBlock.patchy;
  return null;
}

/// How much healthy driving there is to learn from (E4-US1).
class Coverage {
  static const minDays = 3;
  static const minMinutes = 60;

  /// Three minutes each of idle, town and highway.
  static const minStateWindows = 36;

  final days = <String>{};
  double minutes = 0;
  int idle = 0, city = 0, highway = 0;

  void add(DriveData drive) {
    days.add(drive.day);
    minutes += drive.usableMinutes;
    for (final w in drive.windows) {
      switch (w.state) {
        case DrivingState.idling:
          idle++;
        case DrivingState.highwayCruising:
          highway++;
        case DrivingState.engineOff ||
            DrivingState.insufficient ||
            DrivingState.reading ||
            DrivingState.noData:
          break;
        default:
          city++;
      }
    }
  }

  bool get enoughIdle => idle >= minStateWindows;
  bool get enoughCity => city >= minStateWindows;
  bool get enoughHighway => highway >= minStateWindows;

  bool get ready =>
      days.length >= minDays &&
      minutes >= minMinutes &&
      enoughIdle &&
      enoughCity &&
      enoughHighway;

  /// 0 to 1: the mean of the five goals, so each kind of driving counts.
  double get fraction =>
      [
        days.length / minDays,
        minutes / minMinutes,
        idle / minStateWindows,
        city / minStateWindows,
        highway / minStateWindows,
      ].fold(0.0, (sum, v) => sum + math.min(v, 1)) /
      5;
}

/// One drive's value of a check that has one number per drive.
typedef DriveValue = ({String tripId, double value, double? ambient});

/// What has been learnt for one check of one car.
class CheckLearning {
  CheckLearning(this.check);
  final Check check;

  /// For the checks learnt window by window. Driving in new conditions makes a new
  /// version of it.
  Baseline? baseline;

  /// For the others: the healthy drives it was learnt from, at most ten.
  final values = <DriveValue>[];
  double? normal;

  /// No drive has the readings this check needs.
  bool noReadings = true;

  /// Readings exist, but the outside temperature is missing.
  bool noAmbient = false;

  bool get learnt => baseline != null || normal != null;

  /// The range of the per-drive values.
  (double, double) get range => (
    values.map((v) => v.value).reduce(math.min),
    values.map((v) => v.value).reduce(math.max),
  );

  Map<String, Object?> toJson() =>
      baseline?.toJson() ??
      {
        'check': check.name,
        'version': 1,
        'algorithm': 'drive_median',
        'normal': normal,
        'drives': [
          for (final v in values)
            {'trip_id': v.tripId, 'value': v.value, 'ambient_c': v.ambient},
        ],
      };
}

class CarLearning {
  const CarLearning({
    required this.coverage,
    required this.blocked,
    required this.checks,
    required this.drives,
  });

  /// Healthy driving seen so far, per family: a repair starts a family afresh.
  final Map<FaultFamily, Coverage> coverage;

  /// Drives that may not teach, and why.
  final Map<String, TeachBlock> blocked;
  final Map<Check, CheckLearning> checks;

  /// All finished drives of the car.
  final int drives;

  /// Each family has one check it cannot do without.
  static Check mainCheck(FaultFamily family) => switch (family) {
    FaultFamily.cooling => Check.coolant,
    FaultFamily.battery => Check.charging,
    FaultFamily.fuel => Check.trim,
    FaultFamily.idle => Check.idle,
  };

  CheckLearning main(FaultFamily family) => checks[mainCheck(family)]!;
}

/// Learns a car's normal from its drives. The same drives always give the same
/// answer, so a drive that is deleted, tagged as faulty or given its outside
/// temperature late only needs another run.
///
/// [relearn]: families to learn again from a time on, after a repair (E4-US6).
CarLearning learnCar(
  List<DriveData> drives, {
  Map<FaultFamily, DateTime> relearn = const {},
  bool demo = false,
}) {
  final ordered = [...drives]
    ..sort((a, b) => a.trip.startedAt.compareTo(b.trip.startedAt));
  final blocked = <String, TeachBlock>{
    for (final d in ordered) d.trip.id: ?teachBlock(d, demo: demo),
  };
  final resting = _restingVoltages(ordered);
  final closedLoopKnown = ordered.any(
    (d) => d.windows.any((w) => w.closedLoop != null),
  );
  final coverage = <FaultFamily, Coverage>{};
  final checks = <Check, CheckLearning>{};
  for (final family in FaultFamily.values) {
    final since = relearn[family];
    final teachers = [
      for (final d in ordered)
        if (!blocked.containsKey(d.trip.id) &&
            (since == null || !d.trip.startedAt.isBefore(since)))
          d,
    ];
    final seen = coverage[family] = Coverage();
    teachers.forEach(seen.add);
    for (final check in Check.values.where((c) => c.family == family)) {
      checks[check] = check.perWindow
          ? _learnWindows(check, teachers, closedLoopKnown)
          : _learnDrives(check, teachers, resting);
    }
  }
  return CarLearning(
    coverage: coverage,
    blocked: blocked,
    checks: checks,
    drives: ordered.length,
  );
}

CheckLearning _learnWindows(
  Check check,
  List<DriveData> drives,
  bool closedLoopKnown,
) {
  final out = CheckLearning(check);
  final coverage = Coverage();
  final learning = <TripWindow>[];

  /// Windows in conditions the baseline does not know yet.
  final fresh = <TripWindow>[];
  bool uses(DriveWindow w) => check.uses(w, closedLoopKnown: closedLoopKnown);
  for (final d in drives) {
    final windows = <TripWindow>[
      for (final w in d.windows)
        if (uses(w)) (tripId: d.trip.id, day: d.day, window: w),
    ];
    if (windows.isNotEmpty) {
      out.noReadings = false;
    } else if (check.byAmbient &&
        d.windows.any((w) => w.ambient == null && uses(w.withAmbient(20)))) {
      out.noAmbient = true;
    }
    final base = out.baseline;
    if (base == null) {
      coverage.add(d);
      learning.addAll(windows);
      if (coverage.ready) out.baseline = Baseline.learn(check, learning);
      continue;
    }
    // Conditions already known are left as they were learnt. Otherwise a fault
    // that grows slowly would be learnt as normal.
    fresh.addAll([
      for (final w in windows)
        if (!base.knows(w.window)) w,
    ]);
    final cells = <String, (int, Set<String>)>{};
    for (final w in fresh) {
      final cell = conditionCell(w.window);
      final (n, days) = cells[cell] ?? (0, <String>{});
      cells[cell] = (n + 1, days..add(w.day));
    }
    if (cells.values.any((c) => c.$1 >= Baseline.minCell && c.$2.length >= 2)) {
      final wider = Baseline.learn(check, [
        ...base.windows,
        ...fresh,
      ], version: base.version + 1);
      if (wider != null) {
        out.baseline = wider;
        fresh.clear();
      }
    }
  }
  return out;
}

/// The first voltage of a day after four hours parked, by trip (E13-US1). Before
/// the first recorded drive nobody knows how long the car stood.
Map<String, double> _restingVoltages(List<DriveData> drives) {
  final out = <String, double>{};
  final days = <String>{};
  DateTime? lastEnd;
  for (final d in drives) {
    final volts = d.trip.restingVoltageV, at = d.trip.restingVoltageAt;
    if (volts != null &&
        at != null &&
        lastEnd != null &&
        at.difference(lastEnd) >= const Duration(hours: 4) &&
        days.add(d.day)) {
      out[d.trip.id] = volts;
    }
    final end = d.trip.endedAt ?? d.trip.startedAt;
    if (lastEnd == null || end.isAfter(lastEnd)) lastEnd = end;
  }
  return out;
}

CheckLearning _learnDrives(
  Check check,
  List<DriveData> drives,
  Map<String, double> resting,
) {
  final out = CheckLearning(check);
  final days = <String>{};
  for (final d in drives) {
    final value = switch (check) {
      Check.warmUp => warmUpMinutes(d.windows),
      // Short trips burn most of their fuel cold (E14-US2-TC2).
      Check.fuelUse =>
        windowKm(d.windows) < 5 ? null : litresPer100Km(d.windows),
      _ => resting[d.trip.id],
    };
    if (value == null) continue;
    out.noReadings = false;
    // The first ten only, so that slow drift is not learnt as normal.
    if (out.values.length == 10) break;
    final known = [for (final w in d.windows) ?w.ambient];
    out.values.add((
      tripId: d.trip.id,
      value: value,
      ambient: known.isEmpty
          ? null
          : known.reduce((a, b) => a + b) / known.length,
    ));
    days.add(d.day);
  }
  if (out.values.length >= 4 && days.length >= 3) {
    out.normal = median(out.values.map((v) => v.value));
  }
  return out;
}
