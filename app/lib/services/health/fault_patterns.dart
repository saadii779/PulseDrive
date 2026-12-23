import 'checks.dart';
import 'health_engine.dart';

/// What the differences point to. A pattern is a reason to look, not a diagnosis.
enum FaultPattern {
  fan,
  hotAtAnySpeed,
  hot,
  thermostat,
  slowWarmUp,
  alternatorUnderLoad,
  lowCharging,
  weakBattery,
  vacuumLeak,
  lean,
  rich,
  highIdle,
  lowIdle,
  moreFuel,
}

/// The group was judged lately and is close to normal.
bool _calm(CheckResult r, Group group) {
  final points = r.of(group);
  return points.length >= 2 &&
      typicalDifference(points).abs() < r.check.smallestFault / 2;
}

/// Names the fault by where the difference shows and where it does not (E4-US5).
FaultPattern patternOf(Alarm alarm, CheckResult result) {
  final at = alarm.groups;
  switch (alarm.check) {
    case Check.coolant:
      if (!alarm.above) return FaultPattern.thermostat;
      if (at.contains(Group.highway)) return FaultPattern.hotAtAnySpeed;
      if (at.contains(Group.slow) && _calm(result, Group.highway)) {
        return FaultPattern.fan;
      }
      // Without a recent highway drive the fan cannot be told from the rest.
      return FaultPattern.hot;
    case Check.warmUp:
      return FaultPattern.slowWarmUp;
    case Check.charging:
      return at.contains(Group.acOn) &&
              !at.contains(Group.acNotOn) &&
              _calm(result, Group.acNotOn)
          ? FaultPattern.alternatorUnderLoad
          : FaultPattern.lowCharging;
    case Check.resting:
      return FaultPattern.weakBattery;
    case Check.trim:
      if (!alarm.above) return FaultPattern.rich;
      return at.contains(Group.slow) && _calm(result, Group.highway)
          ? FaultPattern.vacuumLeak
          : FaultPattern.lean;
    case Check.fuelUse:
      return FaultPattern.moreFuel;
    case Check.idle:
      return alarm.above ? FaultPattern.highIdle : FaultPattern.lowIdle;
  }
}
