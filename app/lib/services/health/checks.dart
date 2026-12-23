import '../../models/health.dart';
import '../driving/driving_state.dart';
import 'condition_model.dart';
import 'drive_window.dart';

/// Conditions a car's normal is shown for separately: hot in traffic can be normal
/// where the same reading at speed is not.
enum Pace {
  slow(Bi('In traffic', 'ٹریفک میں')),
  town(Bi('In town', 'شہر میں')),
  highway(Bi('Highway', 'ہائی وے'));

  const Pace(this.label);
  final Bi label;

  static Pace of(DriveWindow w) => switch (w[Signal.speed] ?? 0) {
    < 20 => slow,
    < 60 => town,
    _ => highway,
  };
}

/// What the app learns the normal value of. Judging a drive against it is anomaly
/// detection, which belongs to FYP-II (branch claude/fault-checks).
enum Check {
  /// Coolant temperature after ten minutes of running (E12-US1).
  coolant(
    Bi('Coolant temperature', 'کولنٹ کا درجہ حرارت'),
    FaultFamily.cooling,
    '°C',
    0,
  ),

  /// Minutes from 50 to 75 °C (E12-US2).
  warmUp(
    Bi('Warm-up, 50 to 75 °C', 'گرم ہونے کا وقت'),
    FaultFamily.cooling,
    'min',
    1,
  ),

  /// Voltage with the engine running (E13-US1, E13-US2).
  charging(
    Bi('Voltage, engine running', 'چلتے انجن کا وولٹیج'),
    FaultFamily.battery,
    'V',
    1,
  ),

  /// Battery voltage before the first start of the day (E13-US1).
  resting(
    Bi('Battery before the first start', 'اسٹارٹ سے پہلے بیٹری'),
    FaultFamily.battery,
    'V',
    1,
  ),

  /// Short plus long fuel trim in closed loop (E14-US1).
  trim(Bi('Fuel correction', 'فیول کی درستگی'), FaultFamily.fuel, '%', 1),

  /// Litres per 100 km (E14-US2).
  fuelUse(
    Bi('Fuel use, estimated', 'پیٹرول کا اندازاً خرچ'),
    FaultFamily.fuel,
    'L/100 km',
    1,
  ),

  /// Warm idle speed (E15-US1).
  idle(
    Bi('Idle speed, warm engine', 'گرم انجن کی آئیڈل رفتار'),
    FaultFamily.idle,
    'rpm',
    0,
  );

  const Check(this.label, this.family, this.unit, this.decimals);

  final Bi label;
  final FaultFamily family;
  final String unit;
  final int decimals;

  /// Learnt window by window with a model; the others are one number per drive.
  bool get perWindow =>
      this == coolant || this == charging || this == trim || this == idle;

  /// The conditions its normal value is asked for in.
  bool get byPace => perWindow && this != idle;
  bool get byAc => features.contains(Feature.acOn);
  bool get byAmbient => features.contains(Feature.ambient);

  /// The model's inputs, the same as in ml/pulsedrive_ml/targets.py.
  List<Feature> get features => switch (this) {
    coolant => const [
      Feature.ambient,
      Feature.speed,
      Feature.load,
      Feature.rpm,
      Feature.acOn,
      Feature.acUnknown,
    ],
    charging => const [
      Feature.rpm,
      Feature.acOn,
      Feature.acUnknown,
      Feature.load,
      Feature.ambient,
    ],
    trim => const [Feature.rpm, Feature.load, Feature.idle, Feature.coolant],
    idle => const [
      Feature.acOn,
      Feature.acUnknown,
      Feature.coolant,
      Feature.ambient,
    ],
    _ => const [],
  };

  String format(double value) =>
      '${this == trim && value > 0 ? '+' : ''}'
      '${value.toStringAsFixed(decimals)}';

  double? actual(DriveWindow w) => switch (this) {
    coolant => w[Signal.coolant],
    charging => w[Signal.batteryVoltage],
    trim => w.totalTrim,
    idle => w[Signal.rpm],
    _ => null,
  };

  /// Whether this window counts. [closedLoopKnown]: the car reports its fuel
  /// system; when it does not, warm steady driving stands in for closed loop.
  bool uses(DriveWindow w, {required bool closedLoopKnown}) {
    final right = switch (this) {
      // By time, not by temperature: gating on coolant would hide a thermostat
      // that never lets the engine warm up.
      coolant => w.running && (w.sinceStart ?? 0) > 600,
      charging => w.running,
      trim =>
        w.running &&
            (closedLoopKnown
                ? w.closedLoop == true
                : w.warm && w.state != DrivingState.heavyLoad),
      idle => w.idling && (w[Signal.coolant] ?? 0) > 75,
      _ => false,
    };
    return right && actual(w) != null && features.every((f) => f.of(w) != null);
  }
}
