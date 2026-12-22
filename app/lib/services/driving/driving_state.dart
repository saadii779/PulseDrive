import 'dart:math' as math;

import '../../models/obd.dart';
import '../quality/reading_rules.dart';

/// The car's driving state, as the training pipeline sees it.
///
/// Adapted, with credit, from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
/// ml/driving_context/rules.py (evaluate) and lib/services/driving_context: the same
/// transparent rules and hysteresis, and no verdict from stale readings. PulseDrive
/// evaluates training's 5-second window means instead of single readings, so the
/// label on screen is exactly the label the models are trained with
/// (ml/pulsedrive_ml/context.py and windows.py; a shared fixture proves it).
enum DrivingState {
  reading('reading', 'Reading…'),
  noData('noData', 'No data'),
  engineOff('engineOff', 'Engine off'),
  idling('idling', 'Idling'),
  decelerating('decelerating', 'Braking'),
  aggressiveAcceleration('aggressiveAcceleration', 'Hard acceleration'),
  accelerating('accelerating', 'Accelerating'),
  heavyLoad('heavyLoad', 'Heavy load'),
  highwayCruising('highwayCruising', 'Highway'),
  cityCruising('cityCruising', 'City'),
  insufficient('insufficient', 'Not enough data');

  /// The name used in the CSV and by the training pipeline.
  final String id;
  final String label;
  const DrivingState(this.id, this.label);

  static DrivingState? fromId(String id) {
    for (final s in values) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// What a passenger can say the car was actually doing.
  static const passengerChoices = [
    idling,
    cityCruising,
    highwayCruising,
    accelerating,
    decelerating,
    aggressiveAcceleration,
    heavyLoad,
  ];
}

/// Arslan's rules, unchanged (ml/pulsedrive_ml/context.py `evaluate`).
DrivingState evaluateState({
  required double speed,
  required double rpm,
  required double load,
  required double throttle,
  required double acceleration,
  DrivingState previous = DrivingState.reading,
}) {
  if (speed <= (previous == DrivingState.idling ? 2 : 1)) {
    return rpm < 200 ? DrivingState.engineOff : DrivingState.idling;
  }
  if (rpm < 200) return DrivingState.insufficient;
  if (acceleration <= (previous == DrivingState.decelerating ? -.35 : -.55)) {
    return DrivingState.decelerating;
  }
  if (acceleration >=
          (previous == DrivingState.aggressiveAcceleration ? 1.2 : 1.5) &&
      load >= 60 &&
      throttle >= 25) {
    return DrivingState.aggressiveAcceleration;
  }
  if (acceleration >= (previous == DrivingState.accelerating ? .15 : .25)) {
    return DrivingState.accelerating;
  }
  if (load >= (previous == DrivingState.heavyLoad ? 72 : 80)) {
    return DrivingState.heavyLoad;
  }
  return speed >= (previous == DrivingState.highwayCruising ? 75 : 80)
      ? DrivingState.highwayCruising
      : DrivingState.cityCruising;
}

/// One 5-second window: the means the state was decided from.
class StateWindow {
  final DateTime start;
  final double? speed;
  final double? rpm;
  final double? load;
  final double? throttle;

  /// m/s², from the previous window's speed; 0 when there is none.
  final double acceleration;
  final DrivingState state;
  const StateWindow({
    required this.start,
    required this.speed,
    required this.rpm,
    required this.load,
    required this.throttle,
    required this.acceleration,
    required this.state,
  });
}

/// What the screen shows now.
class StateSnapshot {
  final DrivingState state;
  final StateWindow? window;
  const StateSnapshot(this.state, [this.window]);
}

const _inputs = {
  ObdParameter.speed,
  ObdParameter.rpm,
  ObdParameter.load,
  ObdParameter.throttle,
};

/// Bins readings into training's 5-second windows and decides each window's state.
///
/// - Bins are counted from [restart]'s anchor (a trip's first reading, pre-roll
///   included), so they line up with training's windows.
/// - A window's value is the mean of its valid readings; readings no working sensor
///   gives (reading_rules.dart) are left out, as training leaves them out.
/// - A window that overlaps a Bluetooth gap is dropped, as in training.
/// - A bin closes when a reading of a later bin arrives, or on [close].
class DrivingStateTracker {
  /// Trips are saved to the millisecond. Counting windows from finer times here
  /// could put a reading in a different window than training does.
  static DateTime _saved(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
    t.millisecondsSinceEpoch,
    isUtc: true,
  );

  DrivingStateTracker({
    this.width = const Duration(seconds: 5),
    this.staleAfter = const Duration(seconds: 10),
  });

  final Duration width;

  /// No reading for this long: the screen says "No data" rather than an old state.
  final Duration staleAfter;

  DateTime? _anchor;
  int? _bin;
  final List<ObdSample> _open = [];
  final List<(DateTime, DateTime?)> _gaps = [];
  final Map<ObdParameter, ObdSample> _lastGood = {};
  DateTime? _lastReadingAt;

  DrivingState _previous = DrivingState.reading;
  double? _lastSpeed;
  DateTime? _lastStart;
  StateWindow? _latest;

  /// The newest closed window, or null.
  StateWindow? get latest => _latest;

  /// Starts afresh, with bins counted from [anchor] (or the next reading) and no
  /// history.
  void restart([DateTime? anchor]) {
    _anchor = anchor == null ? null : _saved(anchor);
    _bin = null;
    _open.clear();
    _gaps.clear();
    _lastGood.clear();
    _lastReadingAt = null;
    _previous = DrivingState.reading;
    _lastSpeed = null;
    _lastStart = null;
    _latest = null;
  }

  void gapStart(DateTime at) => _gaps.add((at.toUtc(), null));

  void gapEnd(DateTime at) {
    if (_gaps.isNotEmpty && _gaps.last.$2 == null) {
      _gaps[_gaps.length - 1] = (_gaps.last.$1, at.toUtc());
    }
  }

  /// Adds one reading. Returns the window it closed, if any.
  StateWindow? add(ObdSample sample) {
    final at = _saved(sample.receivedAt);
    _anchor ??= at;
    _lastReadingAt = at;
    final bin = at.difference(_anchor!).inMicroseconds ~/ width.inMicroseconds;
    StateWindow? closed;
    if (_bin != null && bin > _bin!) closed = close();
    _bin ??= bin;
    _open.add(sample);
    return closed;
  }

  /// Closes the open bin (at a trip's end). Returns its window, if it makes one.
  StateWindow? close() {
    final bin = _bin;
    if (bin == null) return null;
    final readings = List<ObdSample>.of(_open);
    _open.clear();
    _bin = null;
    final start = _anchor!.add(width * bin);
    final good = _goodReadings(readings);
    if (good.isEmpty || _overlapsGap(start)) return null;

    double? mean(ObdParameter p) {
      final values = [
        for (final s in good)
          if (s.parameter == p) s.value!,
      ];
      if (values.isEmpty) return null;
      return values.reduce((a, b) => a + b) / values.length;
    }

    final speed = mean(ObdParameter.speed), rpm = mean(ObdParameter.rpm);
    final load = mean(ObdParameter.load),
        throttle = mean(ObdParameter.throttle);
    if (speed == null || rpm == null) {
      return _latest = StateWindow(
        start: start,
        speed: speed,
        rpm: rpm,
        load: load,
        throttle: throttle,
        acceleration: 0,
        state: DrivingState.insufficient,
      );
    }
    final acceleration =
        _lastSpeed != null && start.difference(_lastStart!) == width
        ? (speed - _lastSpeed!) / 3.6 / (width.inMicroseconds / 1e6)
        : 0.0;
    final state = evaluateState(
      speed: speed,
      rpm: rpm,
      load: load ?? 0,
      throttle: throttle ?? 0,
      acceleration: acceleration,
      previous: _previous,
    );
    _previous = state;
    _lastSpeed = speed;
    _lastStart = start;
    return _latest = StateWindow(
      start: start,
      speed: speed,
      rpm: rpm,
      load: load,
      throttle: throttle,
      acceleration: acceleration,
      state: state,
    );
  }

  StateSnapshot snapshot(DateTime now) {
    final last = _lastReadingAt;
    if (last != null && now.toUtc().difference(last) > staleAfter) {
      return const StateSnapshot(DrivingState.noData);
    }
    final w = _latest;
    return w == null
        ? const StateSnapshot(DrivingState.reading)
        : StateSnapshot(w.state, w);
  }

  bool _overlapsGap(DateTime start) {
    final end = start.add(width);
    return _gaps.any(
      (g) => start.isBefore(g.$2 ?? DateTime.utc(9999)) && end.isAfter(g.$1),
    );
  }

  /// Valid readings that a working sensor could give, without isolated spikes.
  /// The spike check needs both neighbours, so a reading at the very end of a
  /// bin is judged without its right neighbour (training sees it; a rare
  /// one-window difference, shown in the report's parity figure).
  List<ObdSample> _goodReadings(List<ObdSample> readings) {
    final ok = <ObdSample>[];
    for (final s in readings) {
      if (s.status != ObdSampleStatus.valid || s.value == null) continue;
      final rule = readingRules[s.parameter];
      if (rule != null && rule.rejects(s.value!)) continue;
      ok.add(s);
    }
    final spikes = <ObdSample>{};
    for (final p in ok.map((s) => s.parameter).toSet()) {
      final limit = readingRules[p]?.maxStepPerS;
      if (limit == null) continue;
      final series = [?_lastGood[p], ...ok.where((s) => s.parameter == p)];
      double rate(ObdSample a, ObdSample b) {
        final secs = math.max(
          b.receivedAt.difference(a.receivedAt).inMicroseconds / 1e6,
          0.1,
        );
        return (b.value! - a.value!) / secs;
      }

      for (var k = 1; k < series.length - 1; k++) {
        final into = rate(series[k - 1], series[k]);
        final out = rate(series[k], series[k + 1]);
        if (into.abs() > limit && out.abs() > limit && into.sign != out.sign) {
          spikes.add(series[k]);
        }
      }
    }
    for (final s in ok) {
      _lastGood[s.parameter] = s;
    }
    return [
      for (final s in ok)
        if (!spikes.contains(s)) s,
    ];
  }

  /// Signals the state is decided from (for the screen).
  static Set<ObdParameter> get inputs => _inputs;
}
