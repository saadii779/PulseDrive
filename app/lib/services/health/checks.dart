import '../../models/health.dart';
import '../../models/trip.dart';
import '../driving/driving_state.dart';
import 'condition_model.dart';
import 'drive_window.dart';

/// Conditions whose differences from normal are summed separately, because a fault
/// often shows in one of them only: a dead fan is hot in traffic and fine at speed.
enum Group { slow, town, highway, acOn, acNotOn, all }

/// What the app compares with the car's own normal.
///
/// [smallestFault], [floor] and the group borders are engineering guesses (design
/// doc, 23 Dec 2026). They need real healthy drives and before/after-repair data.
enum Check {
  /// Coolant temperature after ten minutes of running (E12-US1).
  coolant(FaultFamily.cooling, '°C', smallestFault: 5, floor: 1),

  /// Minutes from 50 to 75 °C, as a share of normal (E12-US2).
  warmUp(FaultFamily.cooling, '%', smallestFault: 50, floor: 12, down: false),

  /// Voltage with the engine running (E13-US1, E13-US2).
  charging(FaultFamily.battery, 'V', smallestFault: .3, floor: .05, up: false),

  /// Battery voltage before the first start of the day (E13-US1).
  resting(FaultFamily.battery, 'V', smallestFault: .3, floor: .05, up: false),

  /// Short plus long fuel trim in closed loop (E14-US1).
  trim(FaultFamily.fuel, '%', smallestFault: 5, floor: 1),

  /// Litres per 100 km, as a share of normal (E14-US2).
  fuelUse(FaultFamily.fuel, '%', smallestFault: 15, floor: 4, down: false),

  /// Warm idle speed (E15-US1).
  idle(FaultFamily.idle, 'rpm', smallestFault: 80, floor: 15);

  const Check(
    this.family,
    this.unit, {
    required this.smallestFault,
    required this.floor,
    this.up = true,
    this.down = true,
  });

  final FaultFamily family;
  final String unit;

  /// A condition too variable to show a difference this large is not judged.
  final double smallestFault;

  /// The tolerance never goes below this, however steady the first drives were.
  final double floor;

  /// Whether a rise, or a fall, can be a fault.
  final bool up;
  final bool down;

  /// Judged window by window with a model; the others are one number per drive.
  bool get perWindow =>
      this == coolant || this == charging || this == trim || this == idle;

  bool get needsAmbient =>
      this == coolant || this == charging || this == idle || this == warmUp;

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
    trim => const [
      Feature.rpm,
      Feature.load,
      Feature.idle,
      Feature.coolant,
    ],
    idle => const [
      Feature.acOn,
      Feature.acUnknown,
      Feature.coolant,
      Feature.ambient,
    ],
    _ => const [],
  };

  double? actual(DriveWindow w) => switch (this) {
    coolant => w[Signal.coolant],
    charging => w[Signal.batteryVoltage],
    trim => w.totalTrim,
    idle => w[Signal.rpm],
    _ => null,
  };

  /// Whether this window is judged. [closedLoopKnown]: the car reports its fuel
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
    return right &&
        actual(w) != null &&
        features.every((f) => f.of(w) != null);
  }

  Group group(DriveWindow w) => switch (this) {
    charging => w.ac == AcState.on ? Group.acOn : Group.acNotOn,
    coolant || trim => switch (w[Signal.speed] ?? 0) {
      < 20 => Group.slow,
      < 60 => Group.town,
      _ => Group.highway,
    },
    _ => Group.all,
  };

  List<Group> get groups => switch (this) {
    charging => const [Group.acOn, Group.acNotOn],
    coolant || trim => const [Group.slow, Group.town, Group.highway],
    _ => const [Group.all],
  };
}

/// How easily an alert is raised (E4-US7): the CUSUM limit. One drive adds at most
/// 2.5, so this also sets the fewest bad drives that can raise one.
enum Sensitivity {
  low(7.5, Bi('Fewer alerts', 'کم الرٹ')),
  normal(5, Bi('Normal', 'معمول')),
  high(4, Bi('More alerts', 'زیادہ الرٹ'));

  const Sensitivity(this.limit, this.label);
  final double limit;
  final Bi label;
}
