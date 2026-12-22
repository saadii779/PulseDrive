import 'health.dart';

class TripSignal {
  const TripSignal({
    required this.name,
    required this.unit,
    required this.values,
    required this.low,
    required this.high,
    this.decimals = 0,
  });
  final String name;
  final String unit;

  /// Evenly spaced over the trip. Null is a missing reading and stays a gap.
  final List<double?> values;
  final double low;
  final double high;
  final int decimals;
}

class SampleTrip {
  const SampleTrip({
    required this.when,
    required this.minutes,
    required this.km,
    required this.outsideC,
    required this.acMinutes,
    required this.stateMinutes,
    this.flagged,
    this.signals = const [],
  });
  final String when;
  final int minutes;
  final double km;
  final int outsideC;

  /// Null when nobody tapped the AC button on this trip.
  final int? acMinutes;
  final Map<String, int> stateMinutes;
  final FaultFamily? flagged;
  final List<TripSignal> signals;
}

class TroubleCode {
  const TroubleCode({
    required this.code,
    required this.pending,
    required this.meaning,
    required this.advice,
  });
  final String code;
  final bool pending;
  final Bi meaning;
  final Bi advice;
}
