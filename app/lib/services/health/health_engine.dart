import 'dart:math' as math;

import '../../models/health.dart';
import '../../models/trip.dart';
import '../driving/driving_state.dart';
import 'baseline.dart';
import 'checks.dart';
import 'condition_model.dart';
import 'drive_measures.dart';
import 'drive_window.dart';

/// One finished drive as the checks see it.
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

  /// Five minutes of running engine, or the drive is not judged (E4-US3).
  bool get longEnough => runningWindows >= 60;
}

/// Why a drive may not teach what is normal (E4-US4).
enum TeachBlock {
  test(Bi('it is marked as a test', 'اسے ٹیسٹ نشان زد کیا گیا ہے')),
  knownFault(
    Bi('it is marked as a known fault', 'اسے خرابی والا سفر نشان زد کیا گیا ہے'),
  ),
  engineLight(Bi('the engine light was on', 'انجن لائٹ جل رہی تھی')),
  codes(Bi('the car had trouble codes', 'گاڑی میں خرابی کے کوڈ موجود تھے')),
  notScanned(
    Bi('the engine light could not be read', 'انجن لائٹ پڑھی نہیں جا سکی'),
  ),
  short(Bi('it was under five minutes', 'سفر پانچ منٹ سے کم تھا')),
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

  bool get ready =>
      days.length >= minDays &&
      minutes >= minMinutes &&
      idle >= minStateWindows &&
      city >= minStateWindows &&
      highway >= minStateWindows;
}

/// One drive's mean difference from normal in one group.
class GroupPoint {
  GroupPoint({
    required this.tripId,
    required this.at,
    required this.group,
    required this.actual,
    required this.expected,
    required this.sigma,
  });

  final String tripId;
  final DateTime at;
  final Group group;
  final double actual;
  final double expected;
  final double sigma;

  double get difference => actual - expected;

  /// In tolerances. One drive counts at most three, so one bad drive cannot raise
  /// an alert alone (E15-US1-TC2).
  double get x => (difference / sigma).clamp(-3.0, 3.0);

  /// The running sums after this drive.
  double up = 0, down = 0;
}

/// The middle one of the last three drives. An alert needs this to matter, not only
/// the running sum: a small constant error in what was learnt adds up too, and one
/// extreme drive cannot move the middle value.
double typicalDifference(List<GroupPoint> points) => points.length < 2
    ? 0
    : median(
        points
            .sublist(math.max(0, points.length - 3))
            .map((p) => p.difference),
      );

/// Three or more windows in a row beyond the car's normal, within one drive.
class DriveEvent {
  const DriveEvent({
    required this.tripId,
    required this.check,
    required this.start,
    required this.windows,
    required this.above,
  });
  final String tripId;
  final Check check;
  final DateTime start;
  final int windows;
  final bool above;
}

/// A drift that crossed the limit. It stays open until three judged drives in a
/// row are close to normal again.
class Alarm {
  Alarm({
    required this.check,
    required this.above,
    required this.raisedBy,
    required this.raisedAt,
  });
  final Check check;
  final bool above;
  final String raisedBy;
  final DateTime raisedAt;

  final groups = <Group>{};
  final _open = <Group>{};
  DateTime? clearedAt;

  bool get open => clearedAt == null;

  /// The same after every replay, so an alert keeps its history.
  String get id => '${check.name}:${above ? 'up' : 'down'}:$raisedBy';
}

/// Everything known about one check of one car.
class CheckResult {
  CheckResult(this.check);
  final Check check;

  /// Newest last; empty while learning.
  final baselines = <Baseline>[];

  /// For the checks with one number per drive.
  double? normal;
  Tolerance? tolerance;

  final points = <GroupPoint>[];
  final events = <DriveEvent>[];
  final alarms = <Alarm>[];

  /// Windows that were judged, and that could have been, per drive.
  final judged = <String, (int, int)>{};

  /// No drive has the readings this check needs.
  bool noReadings = true;

  /// Readings exist, but the outside temperature is missing.
  bool noAmbient = false;

  Baseline? get baseline => baselines.lastOrNull;
  bool get learnt => baselines.isNotEmpty || normal != null;

  /// Learnt, but every condition varies too much to judge.
  bool get tooVariable => check.perWindow
      ? baseline != null && !baseline!.tolerances.values.any((t) => t.usable)
      : tolerance != null && !tolerance!.usable;

  Iterable<Alarm> get openAlarms => alarms.where((a) => a.open);

  List<GroupPoint> of(Group group) => [
    for (final p in points)
      if (p.group == group) p,
  ];
}

class CarHealth {
  CarHealth({
    required this.coverage,
    required this.blocked,
    required this.results,
    required this.drives,
  });

  /// Healthy driving seen so far, per family: a repair starts a family afresh.
  final Map<FaultFamily, Coverage> coverage;

  /// Drives that may not teach, and why.
  final Map<String, TeachBlock> blocked;
  final Map<Check, CheckResult> results;
  final int drives;

  /// Each check whose alert is open.
  List<Alarm> get openAlarms => [
    for (final r in results.values) ...r.openAlarms,
  ];
}

/// What the owner set.
class HealthSettings {
  const HealthSettings({this.sensitivity = const [], this.relearn = const {}});

  /// Changes in time order. Each applies from its time on, so moving it never
  /// rewrites the past (E4-US7).
  final List<(DateTime, Sensitivity)> sensitivity;

  /// Learn again from this time on, after a repair (E4-US6).
  final Map<FaultFamily, DateTime> relearn;

  Sensitivity at(DateTime time) {
    var out = Sensitivity.normal;
    for (final (from, level) in sensitivity) {
      if (!from.isAfter(time)) out = level;
    }
    return out;
  }
}

/// Works a car's health out from its drives. The same drives and settings always
/// give the same answer, so a drive that is deleted, tagged as faulty or given
/// its outside temperature late only needs another run.
CarHealth assess(
  List<DriveData> drives, {
  HealthSettings settings = const HealthSettings(),
  bool demo = false,
}) {
  final ordered = [...drives]
    ..sort((a, b) => a.trip.startedAt.compareTo(b.trip.startedAt));
  final blocked = <String, TeachBlock>{
    for (final d in ordered) d.trip.id: ?teachBlock(d, demo: demo),
  };
  // Pretend and trial drives say nothing about the car, so they are not judged.
  final counted = [
    for (final d in ordered)
      if (blocked[d.trip.id] != TeachBlock.test) d,
  ];
  final closedLoopKnown = counted.any(
    (d) => d.windows.any((w) => w.closedLoop != null),
  );
  final coverage = {for (final f in FaultFamily.values) f: Coverage()};
  final results = <Check, CheckResult>{};
  for (final check in Check.values) {
    final since = settings.relearn[check.family];
    final mine = [
      for (final d in counted)
        if (since == null || !d.trip.startedAt.isBefore(since)) d,
    ];
    results[check] = check.perWindow
        ? _WindowRun(check, settings, blocked, closedLoopKnown).run(mine)
        : _DriveRun(check, settings, blocked).run(mine);
  }
  for (final family in FaultFamily.values) {
    final since = settings.relearn[family];
    for (final d in counted) {
      if (blocked.containsKey(d.trip.id)) continue;
      if (since != null && d.trip.startedAt.isBefore(since)) continue;
      coverage[family]!.add(d);
    }
  }
  return CarHealth(
    coverage: coverage,
    blocked: blocked,
    results: results,
    drives: counted.length,
  );
}

/// The running sums shared by both kinds of check.
abstract class _Run {
  _Run(this.check, this.settings, this.blocked) : out = CheckResult(check);

  final Check check;
  final HealthSettings settings;
  final Map<String, TeachBlock> blocked;
  final CheckResult out;

  static const slack = .5;
  final _up = <Group, double>{};
  final _down = <Group, double>{};
  final _calm = <Group, int>{};

  /// Nothing is drifting, so new conditions may be learnt.
  bool get quiet => [..._up.values, ..._down.values].every((v) => v < 2.5);

  void judge(GroupPoint p) {
    final limit = settings.at(p.at).limit;
    // Capped, so that a long fault does not take as long to be forgotten.
    double next(double before, double step) =>
        (before + step - slack).clamp(0, 2 * limit);
    var up = check.up ? next(_up[p.group] ?? 0, p.x) : 0.0;
    var down = check.down ? next(_down[p.group] ?? 0, -p.x) : 0.0;
    final calm = p.x.abs() < 1 ? (_calm[p.group] ?? 0) + 1 : 0;
    _calm[p.group] = calm;
    out.points.add(p);
    final lately = typicalDifference(out.of(p.group));
    if (up > limit && lately >= check.smallestFault / 2) _raise(p, true);
    if (down > limit && -lately >= check.smallestFault / 2) _raise(p, false);
    if (calm >= 3) {
      for (final a in out.openAlarms.toList()) {
        if (a._open.remove(p.group)) up = down = 0;
        if (a._open.isEmpty) a.clearedAt = p.at;
      }
    }
    p
      ..up = up
      ..down = down;
    _up[p.group] = up;
    _down[p.group] = down;
  }

  void _raise(GroupPoint p, bool above) {
    var alarm = out.openAlarms.where((a) => a.above == above).firstOrNull;
    if (alarm == null) {
      alarm = Alarm(
        check: check,
        above: above,
        raisedBy: p.tripId,
        raisedAt: p.at,
      );
      out.alarms.add(alarm);
    }
    alarm.groups.add(p.group);
    alarm._open.add(p.group);
  }
}

class _WindowRun extends _Run {
  _WindowRun(super.check, super.settings, super.blocked, this.closedLoopKnown);
  final bool closedLoopKnown;

  final _learning = <TripWindow>[];
  final _new = <TripWindow>[];
  final _coverage = Coverage();

  CheckResult run(List<DriveData> drives) {
    for (final d in drives) {
      final id = d.trip.id;
      final windows = <TripWindow>[
        for (final w in d.windows)
          if (check.uses(w, closedLoopKnown: closedLoopKnown))
            (tripId: id, day: d.day, window: w),
      ];
      if (windows.isNotEmpty) {
        out.noReadings = false;
      } else if (check.needsAmbient &&
          d.windows.any(
            (w) => check.uses(
              w.withAmbient(20),
              closedLoopKnown: closedLoopKnown,
            ),
          )) {
        out.noAmbient = true;
      }
      final teaches = !blocked.containsKey(id);
      final base = out.baseline;
      if (base == null) {
        if (!teaches) continue;
        _coverage.add(d);
        _learning.addAll(windows);
        if (!_coverage.ready) continue;
        final learnt = Baseline.learn(check, List.of(_learning));
        if (learnt != null) out.baselines.add(learnt);
        continue;
      }
      if (d.longEnough) _judge(d, windows, base);
      if (teaches && quiet) _extend(windows, base);
    }
    return out;
  }

  void _judge(DriveData d, List<TripWindow> windows, Baseline base) {
    final id = d.trip.id;
    final known = [
      for (final w in windows)
        if (base.knows(w.window)) w.window,
    ];
    out.judged[id] = (known.length, windows.length);
    for (final group in check.groups) {
      final tolerance = base.tolerances[group];
      final mine = [
        for (final w in known)
          if (check.group(w) == group) w,
      ];
      if (tolerance == null ||
          !tolerance.usable ||
          mine.length < Baseline.minGroupWindows) {
        continue;
      }
      judge(
        GroupPoint(
          tripId: id,
          at: d.trip.startedAt,
          group: group,
          actual:
              mine.fold(0.0, (s, w) => s + check.actual(w)!) / mine.length,
          expected:
              mine.fold(0.0, (s, w) => s + base.model.predict(w)) /
              mine.length,
          sigma: tolerance.sigma,
        ),
      );
    }
    _findEvents(id, known, base);
  }

  /// Adapted, with credit, from AutoPulseAI's score (ml/model.py): three windows
  /// in a row, about 15 s. PulseDrive also respects the fault's direction.
  void _findEvents(String id, List<DriveWindow> known, Baseline base) {
    var streak = <DriveWindow>[];
    bool? above;
    void close() {
      if (streak.length >= 3) {
        out.events.add(
          DriveEvent(
            tripId: id,
            check: check,
            start: streak.first.start,
            windows: streak.length,
            above: above!,
          ),
        );
      }
      streak = [];
      above = null;
    }

    for (final w in known) {
      final z = base.z(w);
      final side = z > base.limitZ && check.up
          ? true
          : z < -base.limitZ && check.down
          ? false
          : null;
      final follows =
          streak.isEmpty ||
          w.start.difference(streak.last.start) == DriveWindow.width;
      if (!follows || side != above) close();
      if (side == null) continue;
      above = side;
      streak.add(w);
    }
    close();
  }

  /// Adds conditions the car had not been driven in, as a new version. Windows of
  /// known conditions are left out, so slow drift is never learnt as normal.
  void _extend(List<TripWindow> windows, Baseline base) {
    _new.addAll([
      for (final w in windows)
        if (!base.knows(w.window)) w,
    ]);
    final cells = <String, (int, Set<String>)>{};
    for (final w in _new) {
      final cell = conditionCell(w.window);
      final (n, days) = cells[cell] ?? (0, <String>{});
      cells[cell] = (n + 1, days..add(w.day));
    }
    final enough = cells.values.any(
      (c) => c.$1 >= Baseline.minCell && c.$2.length >= 2,
    );
    if (!enough) return;
    final wider = Baseline.learn(check, [
      ...base.windows,
      ..._new,
    ], version: base.version + 1);
    if (wider == null) return;
    out.baselines.add(wider);
    _new.clear();
  }
}

/// Checks with one number per drive.
class _DriveRun extends _Run {
  _DriveRun(super.check, super.settings, super.blocked);

  final _healthy = <(double, double?, String)>[];
  final _new = <(double, double?, String)>[];
  DateTime? _lastEnd;
  String? _restingDay;

  double? _value(DriveData d) {
    switch (check) {
      case Check.warmUp:
        return warmUpMinutes(d.windows);
      case Check.fuelUse:
        // Short trips burn most of their fuel cold (E14-US2-TC2).
        return windowKm(d.windows) < 5 ? null : litresPer100Km(d.windows);
      case Check.resting:
        final volts = d.trip.restingVoltageV, at = d.trip.restingVoltageAt;
        final last = _lastEnd;
        // Only after four hours parked, and once a day (E13-US1). Before the
        // first recorded drive nobody knows how long the car stood.
        if (volts == null || at == null || last == null) return null;
        if (at.difference(last) < const Duration(hours: 4)) return null;
        if (_restingDay == d.day) return null;
        _restingDay = d.day;
        return volts;
      default:
        return null;
    }
  }

  static double? _ambient(DriveData d) {
    final known = [for (final w in d.windows) ?w.ambient];
    return known.isEmpty ? null : known.reduce((a, b) => a + b) / known.length;
  }

  /// Shares of normal for the measures whose size depends on the car.
  double _difference(double value, double normal) => switch (check) {
    Check.resting => value - normal,
    _ => (value / normal - 1) * 100,
  };

  void _learn(List<(double, double?, String)> from) {
    out.normal = median(from.map((v) => v.$1));
    // Each drive against the median of the others, as with the models.
    final off = [
      for (var i = 0; i < from.length; i++)
        _difference(
          from[i].$1,
          median([
            for (var j = 0; j < from.length; j++)
              if (j != i) from[j].$1,
          ]),
        ),
    ];
    out.tolerance = toleranceFrom(check, off);
  }

  bool _known(double? ambient) {
    if (!check.needsAmbient) return true;
    if (ambient == null) return false;
    final seen = _healthy.map((v) => v.$2!);
    return ambient >= seen.reduce(math.min) - Baseline.ambientMargin &&
        ambient <= seen.reduce(math.max) + Baseline.ambientMargin;
  }

  CheckResult run(List<DriveData> drives) {
    for (final d in drives) {
      final value = _value(d);
      final end = d.trip.endedAt ?? d.trip.startedAt;
      if (_lastEnd == null || end.isAfter(_lastEnd!)) _lastEnd = end;
      if (value == null) continue;
      final ambient = _ambient(d);
      if (check.needsAmbient && ambient == null) {
        out.noAmbient = true;
        continue;
      }
      out.noReadings = false;
      final teaches = !blocked.containsKey(d.trip.id);
      final entry = (value, ambient, d.day);
      if (out.normal == null) {
        if (!teaches) continue;
        _healthy.add(entry);
        if (_healthy.length >= 4 && {for (final v in _healthy) v.$3}.length >= 3) {
          _learn(_healthy);
        }
        continue;
      }
      if (!_known(ambient)) {
        if (!teaches || !quiet) continue;
        _new.add(entry);
        if (_new.length >= 3) {
          _healthy.addAll(_new);
          _new.clear();
          _learn(_healthy);
        }
        continue;
      }
      out.judged[d.trip.id] = (1, 1);
      if (!out.tolerance!.usable) continue;
      final difference = _difference(value, out.normal!);
      judge(
        GroupPoint(
          tripId: d.trip.id,
          at: d.trip.startedAt,
          group: Group.all,
          actual: check == Check.resting ? value : difference,
          expected: check == Check.resting ? out.normal! : 0,
          sigma: out.tolerance!.sigma,
        ),
      );
    }
    return out;
  }
}
