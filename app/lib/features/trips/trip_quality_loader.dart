import '../../models/obd.dart';
import '../../services/driving/driving_state.dart';
import '../../models/trip.dart';
import '../../services/quality/reading_quality.dart';
import '../../services/storage/trip_repository.dart';

/// Everything the readings check and the graphs need for one trip.
class LoadedTrip {
  final Trip trip;
  final TripQuality quality;
  final Map<ObdParameter, List<StoredSample>> samples;
  final List<TripEvent> events;

  /// Bluetooth gaps the recorder logged, as (from, to).
  final List<(DateTime, DateTime)> gaps;
  const LoadedTrip(
    this.trip,
    this.quality,
    this.samples,
    this.events,
    this.gaps,
  );

  /// Time span of the readings, or of the trip when there are none.
  (DateTime, DateTime) get span {
    DateTime? first, last;
    for (final list in samples.values) {
      if (list.isEmpty) continue;
      final a = list.first.receivedAt, b = list.last.receivedAt;
      if (first == null || a.isBefore(first)) first = a;
      if (last == null || b.isAfter(last)) last = b;
    }
    final from = first ?? trip.startedAt;
    var to = last ?? trip.endedAt ?? trip.startedAt;
    if (!to.isAfter(from)) to = from.add(const Duration(seconds: 1));
    return (from, to);
  }
}

List<(DateTime, DateTime)> gapSpans(Trip trip, List<TripEvent> events) {
  final spans = <(DateTime, DateTime)>[];
  DateTime? open;
  for (final e in events) {
    if (e.type == TripEventType.gapStart) {
      open = e.at;
    } else if (e.type == TripEventType.gapEnd && open != null) {
      spans.add((open, e.at));
      open = null;
    }
  }
  if (open != null) spans.add((open, trip.endedAt ?? DateTime.now().toUtc()));
  return spans;
}

Future<LoadedTrip> loadTrip(
  TripRepository repo,
  Trip trip,
  List<TripEvent> events,
) async {
  final gaps = gapSpans(trip, events);
  final counts = await repo.sampleCounts(trip.id);
  final samples = <ObdParameter, List<StoredSample>>{};
  final signals = <ObdParameter, SignalQuality>{};
  for (final p in ObdParameter.values) {
    if (!counts.containsKey(p.pid)) continue;
    final list = await repo.samplesOf(trip.id, p.pid);
    samples[p] = list;
    signals[p] = SignalQuality.of(p, list, gaps: gaps);
  }
  return LoadedTrip(trip, TripQuality(signals), samples, events, gaps);
}

/// One line per signal, for the trip detail card and the graphs screen.
String qualitySummary(SignalQuality q, String Function(Duration) interval) {
  if (q.validCount == 0) return '${q.total} readings · no valid readings';
  final parts = [
    '${q.total} readings',
    '${(q.validShare * 100).floor()}% valid',
    if (q.medianInterval != null) 'every ${interval(q.medianInterval!)}',
    if (q.suspiciousCount > 0) '${q.suspiciousCount} suspicious',
    if (q.noDataCount > 0) '${q.noDataCount} no data',
    if (q.invalidCount > 0) '${q.invalidCount} invalid',
    if (q.longestGap != null && q.longestGap! > maxQuietGap)
      'silent ${interval(q.longestGap!)}',
  ];
  return parts.join(' · ');
}

/// The driving states a trip recorded, as (window start, state), in time order.
List<(DateTime, DrivingState)> stateChanges(List<TripEvent> events) => [
  for (final e in events)
    if (e.type == TripEventType.state &&
        DrivingState.fromId(e.value ?? '') != null)
      (e.at, DrivingState.fromId(e.value!)!),
]..sort((a, b) => a.$1.compareTo(b.$1));

/// Time spent in each driving state, and the passenger's checks.
class StateSummary {
  /// Longest first.
  final List<(DrivingState, Duration)> time;
  final int checked;
  final int correct;
  const StateSummary(this.time, this.checked, this.correct);

  bool get recorded => time.isNotEmpty;
  Duration get total => time.fold(Duration.zero, (sum, t) => sum + t.$2);
}

StateSummary stateSummary(LoadedTrip loaded) {
  final changes = stateChanges(loaded.events);
  final end = loaded.trip.endedAt ?? loaded.span.$2;
  final gaps = gapSpans(loaded.trip, loaded.events);
  final time = <DrivingState, Duration>{};
  for (var i = 0; i < changes.length; i++) {
    final from = changes[i].$1;
    final until = i + 1 < changes.length ? changes[i + 1].$1 : end;
    var d = until.difference(from);
    if (d.isNegative) continue;
    // Time with no readings (Bluetooth gap) was not observed in any state.
    for (final (a, b) in gaps) {
      final lo = a.isAfter(from) ? a : from;
      final hi = b.isBefore(until) ? b : until;
      if (hi.isAfter(lo)) d -= hi.difference(lo);
    }
    time[changes[i].$2] = (time[changes[i].$2] ?? Duration.zero) + d;
  }
  var checked = 0, correct = 0;
  for (final e in loaded.events) {
    if (e.type != TripEventType.label) continue;
    final parts = {
      for (final kv in (e.value ?? '').split(';'))
        if (kv.contains('=')) kv.split('=').first: kv.split('=').last,
    };
    if (parts['actual'] == null) continue;
    checked++;
    if (parts['actual'] == parts['shown']) correct++;
  }
  final ordered = time.entries.map((e) => (e.key, e.value)).toList()
    ..sort((a, b) => b.$2.compareTo(a.$2));
  return StateSummary(ordered, checked, correct);
}
