import 'dart:math' as math;

import '../../models/trip.dart';
import 'checks.dart';
import 'condition_model.dart';
import 'drive_window.dart';

/// A window with the drive it belongs to.
typedef TripWindow = ({String tripId, String day, DriveWindow window});

/// Where a signal normally sits in one condition: its middle value, and the range
/// nine out of ten learnt windows fell in.
typedef NormalBand = ({double low, double middle, double high, int windows});

/// One check's learnt normal: a frozen model of the signal's normal value
/// in each condition.
class Baseline {
  Baseline._({
    required this.check,
    required this.version,
    required this.model,
    required this.mae,
    required this.sigma,
    required this.limitZ,
    required this.cellCounts,
    required this.ambientRange,
    required this.windows,
    required this.drives,
  });

  final Check check;
  final int version;
  final ConditionModel model;

  /// Mean error on left-out days, for each candidate model.
  final Map<String, double> mae;

  /// Spread of single windows, and the limit healthy driving stays under. Kept
  /// for the detection of FYP-II, as the laptop pipeline keeps them.
  final double sigma;
  final double limitZ;
  final Map<String, int> cellCounts;
  final (double, double)? ambientRange;
  final List<TripWindow> windows;
  final int drives;

  static const minTrain = 50;
  static const minTest = 10;

  /// Windows of a condition before it may be judged (ml/pulsedrive_ml/score.py).
  static const minCell = 30;
  static const ambientMargin = 5.0;

  static ConditionModel _fit(String name, Check check, List<DriveWindow> on) =>
      name == 'ridge'
      ? RidgeModel.fit(on, (w) => check.actual(w)!, check.features)
      : CellMedianModel.fit(on, (w) => check.actual(w)!);

  static Map<String, int> _count(Iterable<DriveWindow> windows) {
    final out = <String, int>{};
    for (final w in windows) {
      final cell = conditionCell(w);
      out[cell] = (out[cell] ?? 0) + 1;
    }
    return out;
  }

  static (double, double)? _ambient(Check check, Iterable<DriveWindow> on) {
    if (!check.features.contains(Feature.ambient)) return null;
    var low = double.infinity, high = double.negativeInfinity;
    for (final w in on) {
      low = math.min(low, w.ambient!);
      high = math.max(high, w.ambient!);
    }
    return (low, high);
  }

  /// Learns from healthy windows of at least three days, or returns null. The
  /// better of the two models on days it did not see is kept, as in
  /// ml/pulsedrive_ml/selection.py.
  static Baseline? learn(
    Check check,
    List<TripWindow> windows, {
    int version = 1,
  }) {
    final days = {for (final w in windows) w.day}.toList()..sort();
    if (days.length < 3) return null;
    final errors = <String, List<double>>{};
    for (final day in days) {
      final train = [
        for (final w in windows)
          if (w.day != day) w.window,
      ];
      final test = [
        for (final w in windows)
          if (w.day == day) w.window,
      ];
      if (train.length < minTrain || test.length < minTest) continue;
      for (final name in ['ridge', 'cell_median']) {
        final model = _fit(name, check, train);
        final total = test.fold(
          0.0,
          (sum, w) => sum + (check.actual(w)! - model.predict(w)).abs(),
        );
        (errors[name] ??= []).add(total / test.length);
      }
    }
    if (errors.isEmpty) return null;
    final mae = {
      for (final MapEntry(:key, :value) in errors.entries)
        key: value.reduce((a, b) => a + b) / value.length,
    };
    final best = mae['cell_median']! < mae['ridge']! ? 'cell_median' : 'ridge';
    final all = [for (final w in windows) w.window];
    final model = _fit(best, check, all);
    final residuals = [
      for (final w in all) check.actual(w)! - model.predict(w),
    ];
    final sigma = robustSigma(residuals);
    return Baseline._(
      check: check,
      version: version,
      model: model,
      mae: mae,
      sigma: sigma,
      limitZ: calibrateLimit(residuals.map((r) => r / sigma)),
      cellCounts: _count(all),
      ambientRange: _ambient(check, all),
      windows: windows,
      drives: {for (final w in windows) w.tripId}.length,
    );
  }

  /// Whether the car was driven like this often enough while learning.
  bool knows(DriveWindow w) {
    if ((cellCounts[conditionCell(w)] ?? 0) < minCell) return false;
    final range = ambientRange;
    if (range == null) return true;
    return w.ambient! >= range.$1 - ambientMargin &&
        w.ambient! <= range.$2 + ambientMargin;
  }

  /// How far from [ambient] a learnt window may be and still speak for it.
  static const bandReach = 2.5;

  /// The normal range in a condition the owner picks. Built from the learnt
  /// windows that were driven like that, each moved by what the model says the
  /// remaining difference in heat does. Null where the car was not driven enough:
  /// the app then says so instead of guessing. A condition the check does not
  /// depend on is ignored.
  NormalBand? normalFor({
    Pace pace = Pace.town,
    AcState ac = AcState.unknown,
    double? ambient,
  }) {
    final heat = check.byAmbient ? ambient : null;
    if (check.byAmbient && heat == null) return null;
    final values = <double>[];
    for (final (window: w, tripId: _, day: _) in windows) {
      if (check.byPace && Pace.of(w) != pace) continue;
      if (check.byAc && w.ac != ac) continue;
      var value = check.actual(w)!;
      if (heat != null) {
        if ((w.ambient! - heat).abs() > bandReach) continue;
        value += model.predict(w.withAmbient(heat)) - model.predict(w);
      }
      values.add(value);
    }
    if (values.length < minCell) return null;
    values.sort();
    return (
      low: percentile(values, .05),
      middle: percentile(values, .5),
      high: percentile(values, .95),
      windows: values.length,
    );
  }

  double z(DriveWindow w) => (check.actual(w)! - model.predict(w)) / sigma;

  Map<String, Object?> toJson() => {
    'check': check.name,
    'version': version,
    'algorithm': model.name,
    'model': model.toJson(),
    'mae': mae,
    'sigma': sigma,
    'threshold_k': limitZ,
    'ambient_range': ambientRange == null
        ? null
        : [ambientRange!.$1, ambientRange!.$2],
    'cell_counts': cellCounts,
    'trained_windows': windows.length,
    'trip_ids': {for (final w in windows) w.tripId}.toList(),
  };
}
