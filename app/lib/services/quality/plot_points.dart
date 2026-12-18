import '../../models/trip.dart';
import 'reading_quality.dart';

/// One reading as drawn. [index] points back into the trip's readings, so a
/// drawn point is always a real reading, never an average.
class PlotPoint {
  final DateTime at;
  final double value;
  final ReadingMark mark;
  final int index;
  const PlotPoint(this.at, this.value, this.mark, this.index);
}

/// Up to this many readings in the window are all drawn.
const drawEveryReadingUpTo = 600;

bool _inside(DateTime t, DateTime from, DateTime to) =>
    !t.isBefore(from) && !t.isAfter(to);

/// The readings to draw between [from] and [to], one list per unbroken line.
///
/// When the window holds more than [drawEveryReadingUpTo] readings, the window
/// is cut into [buckets] equal slices, and each slice of each line keeps its
/// first, lowest, highest and last reading plus every suspicious one. A spike
/// can therefore never be thinned away.
List<List<PlotPoint>> plotSegments(
  List<StoredSample> samples,
  SignalQuality quality,
  DateTime from,
  DateTime to, {
  int buckets = 300,
}) {
  PlotPoint point(int i) =>
      PlotPoint(samples[i].receivedAt, samples[i].value!, quality.marks[i], i);
  final visible = [
    for (final segment in quality.segments)
      [
        for (final i in segment)
          if (_inside(samples[i].receivedAt, from, to)) i,
      ],
  ].where((g) => g.isNotEmpty).toList();
  final count = visible.fold<int>(0, (n, g) => n + g.length);
  if (count <= drawEveryReadingUpTo) {
    return [
      for (final g in visible) [for (final i in g) point(i)],
    ];
  }

  final span = to.difference(from).inMicroseconds;
  int bucketOf(int i) {
    final offset = samples[i].receivedAt.difference(from).inMicroseconds;
    return (offset * buckets ~/ (span == 0 ? 1 : span)).clamp(0, buckets - 1);
  }

  final out = <List<PlotPoint>>[];
  for (final g in visible) {
    final kept = <int>{};
    var start = 0;
    while (start < g.length) {
      final bucket = bucketOf(g[start]);
      var end = start;
      while (end + 1 < g.length && bucketOf(g[end + 1]) == bucket) {
        end++;
      }
      var low = g[start], high = g[start];
      for (var k = start; k <= end; k++) {
        final i = g[k];
        if (samples[i].value! < samples[low].value!) low = i;
        if (samples[i].value! > samples[high].value!) high = i;
        if (quality.marks[i] == ReadingMark.suspicious) kept.add(i);
      }
      kept.addAll([g[start], low, high, g[end]]);
      start = end + 1;
    }
    out.add([
      for (final i in g)
        if (kept.contains(i)) point(i),
    ]);
  }
  return out;
}

/// "No data" and invalid readings between [from] and [to]. They have no value,
/// so they are drawn as marks on the time axis. Their value is NaN.
List<PlotPoint> plotMarks(
  List<StoredSample> samples,
  SignalQuality quality,
  DateTime from,
  DateTime to,
) => [
  for (var i = 0; i < samples.length; i++)
    if ((quality.marks[i] == ReadingMark.noData ||
            quality.marks[i] == ReadingMark.invalid) &&
        _inside(samples[i].receivedAt, from, to))
      PlotPoint(samples[i].receivedAt, double.nan, quality.marks[i], i),
];
