import 'package:flutter/material.dart';

enum AppLanguage { english, urdu }

/// A text in both languages of the app.
class Bi {
  const Bi(this.en, this.ur);
  final String en;
  final String ur;
  String of(AppLanguage language) => language == AppLanguage.urdu ? ur : en;
}

/// The four fault families (E12 to E15).
enum FaultFamily {
  cooling(Bi('Cooling', 'کولنگ'), Icons.thermostat_rounded),
  battery(Bi('Battery', 'بیٹری'), Icons.battery_charging_full_rounded),
  fuel(Bi('Fuel mixture', 'فیول مکسچر'), Icons.local_gas_station_rounded),
  idle(Bi('Idle', 'آئیڈل'), Icons.av_timer_rounded);

  const FaultFamily(this.label, this.icon);
  final Bi label;
  final IconData icon;
}

enum HealthState {
  /// No check has run on this car.
  unchecked,
  learning,
  normal,
  attention,
}

/// How far the learning period of one family has come (E4-US1).
class LearningProgress {
  const LearningProgress({
    required this.days,
    required this.minutes,
    required this.missing,
  });
  static const daysNeeded = 3;
  static const minutesNeeded = 60;

  final int days;
  final int minutes;

  /// Conditions the car has not been driven in yet.
  final Bi missing;

  double get fraction =>
      ((days / daysNeeded).clamp(0, 1) +
          (minutes / minutesNeeded).clamp(0, 1)) /
      2;
}

/// A reading next to what is normal for this car in the present conditions.
class NormalRange {
  const NormalRange({
    required this.signal,
    required this.unit,
    required this.value,
    required this.low,
    required this.high,
    required this.scaleMin,
    required this.scaleMax,
    this.decimals = 0,
  }) : assert(scaleMin < low && low < high && high < scaleMax);

  final Bi signal;
  final String unit;
  final double value;
  final double low;
  final double high;
  final double scaleMin;
  final double scaleMax;
  final int decimals;

  bool get inside => value >= low && value <= high;
  String format(double v) => v.toStringAsFixed(decimals);
}

/// An explained early warning (E5-US1).
class HealthAlert {
  const HealthAlert({
    required this.title,
    required this.what,
    required this.pattern,
    required this.nextStep,
    required this.perTrip,
    required this.limit,
    required this.unit,
  });
  final Bi title;
  final Bi what;
  final Bi pattern;
  final Bi nextStep;

  /// Mean difference from normal on each trip, oldest first.
  final List<double> perTrip;
  final double limit;
  final String unit;
}

class FamilyHealth {
  const FamilyHealth({
    required this.family,
    required this.state,
    required this.summary,
    required this.short,
    this.range,
    this.learning,
    this.alert,
  });

  /// Every family of a real car, until the fault checks are built.
  static final unchecked = [
    for (final family in FaultFamily.values)
      FamilyHealth(
        family: family,
        state: HealthState.unchecked,
        summary: const Bi('Not checked yet', 'ابھی چیک نہیں ہوا'),
        short: const Bi('Not checked', 'چیک نہیں ہوا'),
      ),
  ];

  final FaultFamily family;
  final HealthState state;
  final Bi summary;

  /// One or two words for the health ring.
  final Bi short;
  final NormalRange? range;
  final LearningProgress? learning;
  final HealthAlert? alert;
}

/// The conditions a reading is judged against.
class DriveContext {
  const DriveContext({required this.outsideC, required this.state});
  final double? outsideC;
  final Bi state;
}

/// How soon an alert needs a mechanic (E5-US5).
enum Severity { low, medium, high }
