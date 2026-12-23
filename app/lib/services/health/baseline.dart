import 'dart:math' as math;

import 'checks.dart';
import 'condition_model.dart';
import 'drive_window.dart';

/// A window with the drive it belongs to.
typedef TripWindow = ({String tripId, String day, DriveWindow window});

/// How far a healthy drive's mean may lie from normal in one condition group.
class Tolerance {
  const Tolerance({
    required this.sigma,
    required this.drives,
    required this.usable,
  });

  final double sigma;

  /// Left-out drives it was measured from.
  final int drives;

  /// False when healthy drives vary too much to show the smallest fault.
  final bool usable;
}

/// Widened for few drives: three of them say little about the real spread.
Tolerance toleranceFrom(Check check, List<double> means) {
  final n = means.length;
  final rms = math.sqrt(means.fold(0.0, (s, m) => s + m * m) / n);
  final sigma = math.max(check.floor, rms * (1 + 2 / n));
  return Tolerance(
    sigma: sigma,
    drives: n,
    usable: sigma * 1.5 <= check.smallestFault,
  );
}

/// One check's learnt normal: a frozen model and the tolerance of each group.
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
    required this.tolerances,
    required this.windows,
    required this.learntAt,
    required this.drives,
  });

  final Check check;
  final int version;
  final ConditionModel model;

  /// Mean error on left-out days, for each candidate model.
  final Map<String, double> mae;

  /// Spread of single windows, for events within a drive.
  final double sigma;
  final double limitZ;
  final Map<String, int> cellCounts;
  final (double, double)? ambientRange;
  final Map<Group, Tolerance> tolerances;
  final List<TripWindow> windows;
  final DateTime learntAt;
  final int drives;

  static const minTrain = 50;
  static const minTest = 10;

  /// Windows of a condition before it may be judged (ml/pulsedrive_ml/score.py).
  static const minCell = 30;
  static const ambientMargin = 5.0;

  /// A group's share of one drive must be at least a minute.
  static const minGroupWindows = 12;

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

  static bool _known(
    DriveWindow w,
    Map<String, int> counts,
    (double, double)? range,
    int needed,
  ) {
    if ((counts[conditionCell(w)] ?? 0) < needed) return false;
    if (range == null) return true;
    final a = w.ambient!;
    return a >= range.$1 - ambientMargin && a <= range.$2 + ambientMargin;
  }

  /// Learns from healthy windows of at least three days, or returns null when no
  /// condition can be checked against a left-out day yet. The better of the two
  /// models on days it did not see is kept, as in ml/pulsedrive_ml/selection.py.
  static Baseline? learn(
    Check check,
    List<TripWindow> windows, {
    int version = 1,
  }) {
    final days = {for (final w in windows) w.day}.toList()..sort();
    if (days.length < 3) return null;
    final errors = <String, List<double>>{};
    final means = <String, Map<Group, List<double>>>{};
    for (final day in days) {
      final train = [
        for (final w in windows)
          if (w.day != day) w.window,
      ];
      final test = [
        for (final w in windows)
          if (w.day == day) w,
      ];
      if (train.length < minTrain || test.length < minTest) continue;
      final counts = _count(train);
      final range = _ambient(check, train);
      for (final name in ['ridge', 'cell_median']) {
        final model = _fit(name, check, train);
        var total = 0.0;
        final perTrip = <(String, Group), (double, int)>{};
        for (final t in test) {
          final r = check.actual(t.window)! - model.predict(t.window);
          total += r.abs();
          if (!_known(t.window, counts, range, CellMedianModel.minCell)) {
            continue;
          }
          final key = (t.tripId, check.group(t.window));
          final (sum, n) = perTrip[key] ?? (0.0, 0);
          perTrip[key] = (sum + r, n + 1);
        }
        (errors[name] ??= []).add(total / test.length);
        final byGroup = means[name] ??= {};
        for (final MapEntry(:key, :value) in perTrip.entries) {
          if (value.$2 < minGroupWindows) continue;
          (byGroup[key.$2] ??= []).add(value.$1 / value.$2);
        }
      }
    }
    if (errors.isEmpty) return null;
    final mae = {
      for (final MapEntry(:key, :value) in errors.entries)
        key: value.reduce((a, b) => a + b) / value.length,
    };
    final best = mae['cell_median']! < mae['ridge']! ? 'cell_median' : 'ridge';
    final tolerances = {
      for (final MapEntry(:key, :value) in means[best]!.entries)
        if (value.length >= 3) key: toleranceFrom(check, value),
    };
    if (tolerances.isEmpty) return null;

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
      tolerances: tolerances,
      windows: windows,
      learntAt: all.map((w) => w.start).reduce((a, b) => a.isAfter(b) ? a : b),
      drives: {for (final w in windows) w.tripId}.length,
    );
  }

  /// Whether the car was driven like this often enough while learning.
  bool knows(DriveWindow w) => _known(w, cellCounts, ambientRange, minCell);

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
    'tolerances': {
      for (final MapEntry(:key, :value) in tolerances.entries)
        key.name: {
          'sigma': value.sigma,
          'drives': value.drives,
          'usable': value.usable,
        },
    },
    'trained_windows': windows.length,
    'trip_ids': {for (final w in windows) w.tripId}.toList(),
  };
}
