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

/// FYP-I learns each car's normal. It does not judge the car, so there is no
/// "healthy" or "faulty" here.
enum HealthState { learning, learnt }

/// How far the learning period of one family has come (E4-US1).
class LearningProgress {
  const LearningProgress({
    required this.days,
    required this.minutes,
    required this.fraction,
    required this.next,
  });
  static const daysNeeded = 3;
  static const minutesNeeded = 60;

  final int days;
  final int minutes;

  /// 0 to 1.
  final double fraction;

  /// What the owner can do to finish it.
  final Bi next;
}

/// What the app knows about one family of one car.
class FamilyHealth {
  const FamilyHealth({
    required this.family,
    required this.state,
    required this.summary,
    required this.short,
    this.learning,
    this.facts = const [],
  });

  final FaultFamily family;
  final HealthState state;
  final Bi summary;

  /// One or two words for the health ring.
  final Bi short;

  /// Null once learnt.
  final LearningProgress? learning;

  /// Learnt values in words: a name, a value, and what it was learnt from.
  final List<(Bi, String, Bi)> facts;
}

/// The conditions of a drive.
class DriveContext {
  const DriveContext({required this.outsideC, required this.state});
  final double? outsideC;
  final Bi state;
}
