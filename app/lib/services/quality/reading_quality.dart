import 'dart:math' as math;

import '../../models/obd.dart';
import '../../models/trip.dart';
import 'reading_rules.dart';

enum ReadingMark { ok, noData, invalid, suspicious }

/// A line breaks when the next reading is later than this, or 3 median intervals.
const minBreak = Duration(seconds: 6);

/// Below this share of valid readings a signal needs a look.
const minValidShare = 0.8;

/// A signal silent for longer than this needs a look.
const maxQuietGap = Duration(seconds: 60);

/// Whether one signal's readings in one trip can be trusted. Readings are never
/// changed; they are only marked.
class SignalQuality {
  final ObdParameter parameter;

  /// One mark per reading, in the order given (time order).
  final List<ReadingMark> marks;

  /// Runs of reading indexes a line may join: broken by long silences, by "no
  /// data" or invalid readings, and by Bluetooth gaps the recorder logged.
  final List<List<int>> segments;
  final Duration? medianInterval;

  /// The longest time between two valid readings.
  final Duration? longestGap;

  const SignalQuality._(
    this.parameter,
    this.marks,
    this.segments,
    this.medianInterval,
    this.longestGap,
  );

  int _count(ReadingMark m) => marks.where((x) => x == m).length;
  int get total => marks.length;
  int get suspiciousCount => _count(ReadingMark.suspicious);
  int get noDataCount => _count(ReadingMark.noData);
  int get invalidCount => _count(ReadingMark.invalid);

  /// Readings a model may use.
  int get validCount => _count(ReadingMark.ok);
  double get validShare => total == 0 ? 0 : validCount / total;

  bool get needsLook =>
      validCount == 0 ||
      suspiciousCount > 0 ||
      validShare < minValidShare ||
      (longestGap != null && longestGap! > maxQuietGap);

  factory SignalQuality.of(
    ObdParameter parameter,
    List<StoredSample> samples, {
    List<(DateTime, DateTime)> gaps = const [],
  }) {
    final rule = readingRules[parameter];
    final marks = [
      for (final s in samples)
        switch (s.quality) {
          ObdSampleStatus.valid when s.value == null => ReadingMark.noData,
          ObdSampleStatus.valid =>
            rule != null && rule.rejects(s.value!)
                ? ReadingMark.suspicious
                : ReadingMark.ok,
          ObdSampleStatus.invalid => ReadingMark.invalid,
          _ => ReadingMark.noData,
        },
    ];
    if (rule?.maxStepPerS != null) {
      _markSpikes(samples, marks, rule!.maxStepPerS!);
    }

    final intervals = [
      for (var i = 1; i < samples.length; i++)
        samples[i].receivedAt.difference(samples[i - 1].receivedAt),
    ]..sort();
    final median = intervals.isEmpty ? null : intervals[intervals.length ~/ 2];
    final limit = median == null
        ? minBreak
        : Duration(
            microseconds: math.max(
              minBreak.inMicroseconds,
              3 * median.inMicroseconds,
            ),
          );

    final segments = <List<int>>[];
    List<int>? current;
    for (var i = 0; i < samples.length; i++) {
      final usable =
          marks[i] == ReadingMark.ok || marks[i] == ReadingMark.suspicious;
      if (!usable) {
        current = null;
        continue;
      }
      if (current != null) {
        final before = samples[current.last].receivedAt;
        final at = samples[i].receivedAt;
        final crossesGap = gaps.any(
          (g) => g.$1.isBefore(at) && g.$2.isAfter(before),
        );
        if (at.difference(before) > limit || crossesGap) current = null;
      }
      if (current == null) {
        current = [];
        segments.add(current);
      }
      current.add(i);
    }

    Duration? longest;
    DateTime? last;
    for (var i = 0; i < samples.length; i++) {
      if (marks[i] != ReadingMark.ok) continue;
      final at = samples[i].receivedAt;
      if (last != null) {
        final gap = at.difference(last);
        if (longest == null || gap > longest) longest = gap;
      }
      last = at;
    }
    return SignalQuality._(parameter, marks, segments, median, longest);
  }

  /// A reading whose step in and step out both exceed [limit] per second, in
  /// opposite directions, between valid neighbours. A real change does not come
  /// straight back.
  static void _markSpikes(
    List<StoredSample> samples,
    List<ReadingMark> marks,
    double limit,
  ) {
    final ok = [
      for (var i = 0; i < samples.length; i++)
        if (marks[i] == ReadingMark.ok) i,
    ];
    double rate(int a, int b) {
      final secs = math.max(
        samples[b].receivedAt.difference(samples[a].receivedAt).inMicroseconds /
            1e6,
        0.1,
      );
      return (samples[b].value! - samples[a].value!) / secs;
    }

    final spikes = <int>[];
    for (var k = 1; k < ok.length - 1; k++) {
      final into = rate(ok[k - 1], ok[k]);
      final out = rate(ok[k], ok[k + 1]);
      if (into.abs() > limit && out.abs() > limit && into.sign != out.sign) {
        spikes.add(ok[k]);
      }
    }
    for (final i in spikes) {
      marks[i] = ReadingMark.suspicious;
    }
  }
}

/// The readings check for a whole trip.
class TripQuality {
  final Map<ObdParameter, SignalQuality> signals;
  const TripQuality(this.signals);

  /// How many signals need a look.
  int get needsLook => signals.values.where((q) => q.needsLook).length;
}
