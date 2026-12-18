import '../models/trip.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int v) => v.toString().padLeft(2, '0');

/// "10 Dec 2026, 13:30" on the phone's clock when the trip was recorded.
String tripDate(Trip trip) => localDateTime(trip.startedAt, trip.tzOffsetMin);

String localDateTime(DateTime utc, int tzOffsetMin) {
  final t = utc.toUtc().add(Duration(minutes: tzOffsetMin));
  return '${t.day} ${_months[t.month - 1]} ${t.year}, '
      '${_two(t.hour)}:${_two(t.minute)}';
}

String localTime(DateTime utc, int tzOffsetMin, {bool seconds = false}) {
  final t = utc.toUtc().add(Duration(minutes: tzOffsetMin));
  final hm = '${_two(t.hour)}:${_two(t.minute)}';
  return seconds ? '$hm:${_two(t.second)}' : hm;
}

/// "5:30 min" or "1:05 h".
String durationText(Duration? d) {
  if (d == null) return 'Recording';
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  if (s >= 3600) return '${s ~/ 3600}:${_two((s % 3600) ~/ 60)} h';
  return '${s ~/ 60}:${_two(s % 60)} min';
}

String distanceText(double? km) =>
    km == null ? '– km' : '${km.toStringAsFixed(1)} km';

String endReasonText(TripEndReason? reason) => switch (reason) {
  TripEndReason.engineOff => 'Engine stopped',
  TripEndReason.adapterLost => 'Adapter lost',
  TripEndReason.user => 'Stopped by you',
  TripEndReason.interrupted => 'App was closed',
  null => 'Recording',
};

String tagText(TripTag tag) => switch (tag) {
  TripTag.normal => 'Normal',
  TripTag.knownFault => 'Known fault',
  TripTag.afterRepair => 'After repair',
  TripTag.test => 'Test',
};

String plural(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// The engine-light check of a trip, for the trip detail.
String engineLightText(Trip trip) {
  final mil = trip.milOn;
  if (!trip.scanned || mil == null) return 'Not checked';
  final codes = trip.storedCodes;
  final light = mil ? 'ON' : 'off';
  if (codes == null) return 'Engine light: $light · Codes not read';
  if (codes.isEmpty) return 'Engine light: $light · No stored codes';
  return mil
      ? 'Engine light: ON · ${codes.join(', ')}'
      : 'Engine light: off · Stored: ${codes.join(', ')}';
}

/// How often a signal was read: "0.3 s", "2 s", "1.5 s", "2 min".
String intervalText(Duration d) {
  final secs = d.inMilliseconds / 1000;
  if (secs < 1) return '${secs.toStringAsFixed(1)} s';
  if (secs < 60) {
    return secs == secs.roundToDouble()
        ? '${secs.round()} s'
        : '${secs.toStringAsFixed(1)} s';
  }
  return '${(secs / 60).round()} min';
}
