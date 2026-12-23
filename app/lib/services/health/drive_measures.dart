import 'condition_model.dart';
import 'drive_window.dart';

/// Distance from window speeds (ml/pulsedrive_ml/trip_checks.py).
double windowKm(List<DriveWindow> windows) =>
    windows.fold(0.0, (km, w) => km + (w[Signal.speed] ?? 0)) *
    DriveWindow.width.inSeconds /
    3600;

const _airFuelRatio = 14.7;
const _petrolGramsPerLitre = 740.0;

/// Estimated from the air the engine takes in. Null without an airflow sensor or
/// under 1 km.
double? litresPer100Km(List<DriveWindow> windows) {
  final flow = [for (final w in windows) ?w[Signal.maf]];
  if (flow.isEmpty) return null;
  final km = windowKm(windows);
  if (km < 1) return null;
  final typical = median(flow);
  final grams =
      windows.fold(0.0, (g, w) => g + (w[Signal.maf] ?? typical)) *
      DriveWindow.width.inSeconds;
  return grams / _airFuelRatio / _petrolGramsPerLitre / km * 100;
}

/// Minutes the coolant took from 50 to 75 °C. Null when the engine was already
/// warm, never got there, or readings were lost on the way.
double? warmUpMinutes(List<DriveWindow> windows) {
  final seen = [
    for (final w in windows)
      if (w.running && w[Signal.coolant] != null) w,
  ];
  if (seen.isEmpty || seen.first[Signal.coolant]! >= 50) return null;
  DateTime? from;
  for (var i = 0; i < seen.length; i++) {
    final w = seen[i];
    if (i > 0 &&
        w.start.difference(seen[i - 1].start) > const Duration(minutes: 1)) {
      return null;
    }
    from ??= w[Signal.coolant]! >= 50 ? w.start : null;
    if (w[Signal.coolant]! >= 75) {
      return w.start.difference(from!).inSeconds / 60;
    }
  }
  return null;
}
