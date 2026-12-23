import 'dart:math' as math;

import '../models/health.dart';
import '../models/sample_trip.dart';

/// Made-up values for judging the screens in phase 1. None of this was measured
/// on a car, and the app labels it as sample data on every tab.
abstract final class SampleData {
  static const carName = 'Honda Civic 2021';

  static const context = DriveContext(
    outsideC: 34,
    state: Bi('In traffic', 'ٹریفک میں'),
  );

  static const speed = 18.0;
  static const rpm = 1240.0;
  static const coolant = 93.0;

  static const otherReadings = [
    ('Engine load', '38', '%'),
    ('Throttle', '16', '%'),
    ('Battery', '14.1', 'V'),
    ('Fuel trim', '+2.3', '%'),
    ('Intake air', '41', '°C'),
    ('Airflow', '6.8', 'g/s'),
  ];

  static const _learnt = Bi('Learnt from 9 drives', '9 سفر سے سیکھا');

  static const health = [
    FamilyHealth(
      family: FaultFamily.cooling,
      state: HealthState.learnt,
      summary: _learnt,
      short: Bi('Learnt', 'سیکھ لیا'),
      facts: [
        (
          Bi('In traffic, AC on, 35 °C', 'ٹریفک، اے سی آن، \u206635 °C\u2069'),
          '91 to 95 °C',
          Bi('Coolant temperature', 'کولنٹ کا درجہ حرارت'),
        ),
        (
          Bi('Highway, AC off, 25 °C', 'ہائی وے، اے سی آف، \u206625 °C\u2069'),
          '87 to 90 °C',
          Bi('Coolant temperature', 'کولنٹ کا درجہ حرارت'),
        ),
      ],
    ),
    FamilyHealth(
      family: FaultFamily.battery,
      state: HealthState.learnt,
      summary: _learnt,
      short: Bi('Learnt', 'سیکھ لیا'),
      facts: [
        (
          Bi('AC on, 35 °C', 'اے سی آن، \u206635 °C\u2069'),
          '13.8 to 14.1 V',
          Bi('Voltage, engine running', 'چلتے انجن کا وولٹیج'),
        ),
      ],
    ),
    FamilyHealth(
      family: FaultFamily.fuel,
      state: HealthState.learning,
      summary: Bi('Still learning', 'ابھی سیکھ رہا ہے'),
      short: Bi('Learning', 'سیکھ رہا ہے'),
      learning: LearningProgress(
        days: 2,
        minutes: 41,
        fraction: .62,
        next: Bi(
          'Next: drive on 1 more day, and on a highway',
          'اگلا قدم: ایک اور دن گاڑی چلائیں، اور ہائی وے پر بھی',
        ),
      ),
    ),
    FamilyHealth(
      family: FaultFamily.idle,
      state: HealthState.learnt,
      summary: _learnt,
      short: Bi('Learnt', 'سیکھ لیا'),
      facts: [
        (
          Bi('AC on, 35 °C', 'اے سی آن، \u206635 °C\u2069'),
          '790 to 850 rpm',
          Bi('Idle speed, warm engine', 'گرم انجن کی آئیڈل رفتار'),
        ),
      ],
    ),
  ];

  static FamilyHealth of(FaultFamily family) =>
      health.firstWhere((h) => h.family == family);

  static final trips = [
    SampleTrip(
      when: 'Today, 8:10 AM',
      minutes: 34,
      km: 14.2,
      outsideC: 34,
      acMinutes: 27,
      stateMinutes: const {'Idle': 8, 'Traffic': 15, 'Cruising': 11},
      signals: [
        TripSignal(name: 'Coolant', unit: '°C', values: _coolant),
        TripSignal(name: 'Battery', unit: 'V', decimals: 1, values: _battery),
      ],
    ),
    const SampleTrip(
      when: 'Yesterday, 6:45 PM',
      minutes: 22,
      km: 11.8,
      outsideC: 31,
      acMinutes: null,
      stateMinutes: {'Idle': 3, 'Traffic': 6, 'Cruising': 13},
    ),
    const SampleTrip(
      when: 'Yesterday, 8:05 AM',
      minutes: 37,
      km: 14.0,
      outsideC: 33,
      acMinutes: 30,
      stateMinutes: {'Idle': 9, 'Traffic': 18, 'Cruising': 10},
    ),
  ];

  static final List<double?> _coolant = List.generate(120, (i) {
    if (i >= 78 && i < 84) return null; // the adapter dropped out here
    final warm = 91 - 45 * math.exp(-i / 9);
    final traffic = i > 48 ? 1.5 * (1 - math.exp(-(i - 48) / 12)) : 0;
    return warm + traffic + .7 * math.sin(i / 3);
  });

  static final List<double?> _battery = List.generate(120, (i) {
    if (i >= 78 && i < 84) return null;
    return 14.1 + .09 * math.sin(i / 4) - (i > 20 && i < 100 ? .08 : 0);
  });

  static const codes = [
    TroubleCode(
      code: 'P0480',
      pending: true,
      meaning: Bi(
        'Cooling fan 1 control circuit problem',
        'کولنگ فین 1 کے کنٹرول سرکٹ میں مسئلہ',
      ),
      advice: Bi(
        'The car has noticed this once and is watching for it again. Have the '
            'fan relay and wiring checked.',
        'گاڑی نے یہ مسئلہ ایک بار دیکھا ہے اور دوبارہ اس پر نظر رکھے ہوئے ہے۔ پنکھے کا ریلے اور وائرنگ چیک کروائیں۔',
      ),
    ),
  ];
}
