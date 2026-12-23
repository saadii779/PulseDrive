// Adapted, with credit, from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// ml/model.py, through PulseDrive's ml/pulsedrive_ml/models.py: the ridge model and
// the condition-median ("regime") model are Arslan's two candidates. PulseDrive adds
// outside temperature and AC to the conditions and fits both on the phone.
import 'dart:math' as math;

import '../../models/trip.dart';
import 'drive_window.dart';

/// Middle value; the mean of the two middle ones for an even count.
double median(Iterable<double> values) {
  final v = values.toList()..sort();
  if (v.isEmpty) throw ArgumentError('No values');
  final mid = v.length ~/ 2;
  return v.length.isOdd ? v[mid] : (v[mid - 1] + v[mid]) / 2;
}

/// Spread that a few extreme values cannot inflate (1.4826 x MAD).
double robustSigma(Iterable<double> values) {
  if (values.isEmpty) return 1e-6;
  final m = median(values);
  return math.max(1.4826 * median(values.map((v) => (v - m).abs())), 1e-6);
}

/// Between two values the answer is read off a straight line, as numpy does.
double percentile(List<double> sorted, double share) {
  final at = share * (sorted.length - 1);
  final low = at.floor(), high = at.ceil();
  return sorted[low] + (sorted[high] - sorted[low]) * (at - low);
}

/// The z a window must pass: 3, or more when healthy driving itself goes beyond.
double calibrateLimit(Iterable<double> z) {
  final v = z.map((x) => x.abs()).toList()..sort();
  if (v.isEmpty) return 3;
  return math.max(3, percentile(v, .995));
}

/// Driving state | AC | 5 °C band of outside temperature.
String conditionCell(DriveWindow w) {
  final ambient = w.ambient;
  final band = ambient == null ? 'na' : '${(ambient / 5).floor() * 5}';
  return '${w.state.id}|${w.ac.name}|$band';
}

/// One input of the ridge model, named as in training.
enum Feature {
  ambient('ambient_c'),
  speed('speed'),
  load('load'),
  rpm('rpm'),
  coolant('coolant'),
  acOn('ac_on'),
  acUnknown('ac_unknown'),
  idle('idle');

  const Feature(this.id);
  final String id;

  double? of(DriveWindow w) => switch (this) {
    ambient => w.ambient,
    speed => w[Signal.speed],
    load => w[Signal.load],
    rpm => w[Signal.rpm],
    coolant => w[Signal.coolant],
    acOn => w.ac == AcState.on ? 1 : 0,
    acUnknown => w.ac == AcState.unknown ? 1 : 0,
    idle => w.idling ? 1 : 0,
  };
}

/// Predicts a signal's normal value from the conditions of a window.
sealed class ConditionModel {
  const ConditionModel();
  String get name;
  double predict(DriveWindow w);

  /// The same layout as ml/pulsedrive_ml/models.py `to_json`.
  Map<String, Object?> toJson();
}

class RidgeModel extends ConditionModel {
  const RidgeModel(
    this.features,
    this.mean,
    this.scale,
    this.coef,
    this.intercept,
  );

  final List<Feature> features;
  final List<double> mean;
  final List<double> scale;
  final List<double> coef;
  final double intercept;

  /// Ridge regression with penalty 1 on standardised inputs, as scikit-learn
  /// solves it: the intercept is not penalised.
  factory RidgeModel.fit(
    List<DriveWindow> windows,
    double Function(DriveWindow) target,
    List<Feature> features,
  ) {
    final n = windows.length, k = features.length;
    final x = [
      for (final w in windows) [for (final f in features) f.of(w)!],
    ];
    final y = [for (final w in windows) target(w)];
    final mean = List.filled(k, 0.0), scale = List.filled(k, 1.0);
    for (var j = 0; j < k; j++) {
      mean[j] = x.fold(0.0, (s, r) => s + r[j]) / n;
      final variance =
          x.fold(0.0, (s, r) => s + math.pow(r[j] - mean[j], 2)) / n;
      final sd = math.sqrt(variance);
      if (sd > 1e-9) scale[j] = sd;
    }
    final yMean = y.fold(0.0, (s, v) => s + v) / n;
    final a = List.generate(k, (_) => List.filled(k, 0.0));
    final b = List.filled(k, 0.0);
    for (var i = 0; i < n; i++) {
      final row = [for (var j = 0; j < k; j++) (x[i][j] - mean[j]) / scale[j]];
      for (var p = 0; p < k; p++) {
        b[p] += row[p] * (y[i] - yMean);
        for (var q = p; q < k; q++) {
          a[p][q] += row[p] * row[q];
        }
      }
    }
    for (var p = 0; p < k; p++) {
      a[p][p] += 1;
      for (var q = 0; q < p; q++) {
        a[p][q] = a[q][p];
      }
    }
    return RidgeModel(features, mean, scale, _solve(a, b), yMean);
  }

  /// The penalty makes the matrix positive definite, so Cholesky always works.
  static List<double> _solve(List<List<double>> a, List<double> b) {
    final k = b.length;
    final l = List.generate(k, (_) => List.filled(k, 0.0));
    for (var i = 0; i < k; i++) {
      for (var j = 0; j <= i; j++) {
        var sum = a[i][j];
        for (var m = 0; m < j; m++) {
          sum -= l[i][m] * l[j][m];
        }
        l[i][j] = i == j ? math.sqrt(sum) : sum / l[j][j];
      }
    }
    final z = List.filled(k, 0.0), out = List.filled(k, 0.0);
    for (var i = 0; i < k; i++) {
      var sum = b[i];
      for (var m = 0; m < i; m++) {
        sum -= l[i][m] * z[m];
      }
      z[i] = sum / l[i][i];
    }
    for (var i = k - 1; i >= 0; i--) {
      var sum = z[i];
      for (var m = i + 1; m < k; m++) {
        sum -= l[m][i] * out[m];
      }
      out[i] = sum / l[i][i];
    }
    return out;
  }

  @override
  String get name => 'ridge';

  @override
  double predict(DriveWindow w) {
    var out = intercept;
    for (var j = 0; j < features.length; j++) {
      out += coef[j] * (features[j].of(w)! - mean[j]) / scale[j];
    }
    return out;
  }

  @override
  Map<String, Object?> toJson() => {
    'algorithm': name,
    'features': [for (final f in features) f.id],
    'mean': mean,
    'scale': scale,
    'coef': coef,
    'intercept': intercept,
  };
}

class CellMedianModel extends ConditionModel {
  const CellMedianModel(this.cells, this.overall);

  /// A condition needs this many windows for a median of its own.
  static const minCell = 20;

  final Map<String, double> cells;
  final double overall;

  factory CellMedianModel.fit(
    List<DriveWindow> windows,
    double Function(DriveWindow) target,
  ) {
    final groups = <String, List<double>>{};
    for (final w in windows) {
      (groups[conditionCell(w)] ??= []).add(target(w));
    }
    return CellMedianModel({
      for (final MapEntry(:key, :value) in groups.entries)
        if (value.length >= minCell) key: median(value),
    }, median(windows.map(target)));
  }

  @override
  String get name => 'cell_median';

  @override
  double predict(DriveWindow w) => cells[conditionCell(w)] ?? overall;

  @override
  Map<String, Object?> toJson() => {
    'algorithm': name,
    'cells': cells,
    'global': overall,
  };
}
