import '../../models/obd.dart';
import '../../models/trip.dart';
import '../driving/driving_state.dart';
import '../quality/reading_quality.dart';

/// The signals the fault checks use, in the order they are stored.
enum Signal {
  rpm(ObdParameter.rpm),
  speed(ObdParameter.speed),
  load(ObdParameter.load),
  throttle(ObdParameter.throttle),
  coolant(ObdParameter.coolant),
  shortTrim(ObdParameter.shortTrim),
  longTrim(ObdParameter.longTrim),
  maf(ObdParameter.maf),
  intake(ObdParameter.intake),
  batteryVoltage(ObdParameter.batteryVoltage);

  const Signal(this.parameter);
  final ObdParameter parameter;
}

/// Five seconds of a drive: the unit every model works on. Built exactly as
/// training builds it (ml/pulsedrive_ml/windows.py, targets.py `prepare`); a
/// shared fixture proves it.
class DriveWindow {
  DriveWindow({
    required this.start,
    required this.values,
    required this.ac,
    required this.running,
    required this.state,
    this.closedLoop,
    this.sinceStart,
    this.ambient,
  }) : assert(values.length == Signal.values.length);

  static const width = Duration(seconds: 5);

  final DateTime start;

  /// One mean per [Signal]; null where nothing valid was read.
  final List<double?> values;
  final AcState ac;
  final bool running;
  final DrivingState state;

  /// Null when the car does not report its fuel system.
  final bool? closedLoop;

  /// Seconds since the engine started.
  final double? sinceStart;

  /// Outside temperature in °C. Missing stays missing.
  final double? ambient;

  double? operator [](Signal signal) => values[signal.index];

  double? get totalTrim {
    final short = this[Signal.shortTrim], long = this[Signal.longTrim];
    return short == null || long == null ? null : short + long;
  }

  bool get idling => state == DrivingState.idling;
  bool get warm => (sinceStart ?? 0) > 600 || (this[Signal.coolant] ?? 0) > 75;

  DriveWindow withAmbient(double? ambient) => DriveWindow(
    start: start,
    values: values,
    ac: ac,
    running: running,
    state: state,
    closedLoop: closedLoop,
    sinceStart: sinceStart,
    ambient: ambient,
  );

  List<Object?> toJson() => [
    start.millisecondsSinceEpoch,
    ac.name,
    running ? 1 : 0,
    state.id,
    closedLoop == null ? null : (closedLoop! ? 1 : 0),
    sinceStart,
    ambient,
    ...values,
  ];

  factory DriveWindow.fromJson(List<Object?> json) => DriveWindow(
    start: DateTime.fromMillisecondsSinceEpoch(json[0]! as int, isUtc: true),
    ac: AcState.values.byName(json[1]! as String),
    running: json[2] == 1,
    state: DrivingState.fromId(json[3]! as String)!,
    closedLoop: json[4] == null ? null : json[4] == 1,
    sinceStart: (json[5] as num?)?.toDouble(),
    ambient: (json[6] as num?)?.toDouble(),
    values: [
      for (var i = 7; i < 7 + Signal.values.length; i++)
        (json[i] as num?)?.toDouble(),
    ],
  );
}

/// Bluetooth gaps, as (from, to). One that never closed lasts until [end].
List<(DateTime, DateTime)> _gaps(List<TripEvent> events, DateTime end) {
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
  if (open != null) spans.add((open, end));
  return spans;
}

/// Cuts one trip into windows. Sensor errors and Bluetooth gaps are left out and
/// nothing is filled in. [samples] and [events] must be in time order.
List<DriveWindow> buildWindows(
  List<StoredSample> samples,
  List<TripEvent> events,
) {
  if (samples.isEmpty) return const [];
  const width = 5000;
  final t0 = samples.first.receivedAt.millisecondsSinceEpoch;
  final byPid = <int, List<StoredSample>>{};
  for (final s in samples) {
    (byPid[s.pid] ??= []).add(s);
  }
  final sums = <int, Map<ObdParameter, (double, int)>>{};
  int? engineStart;
  for (final p in ObdParameter.values) {
    final list = byPid[p.pid];
    if (list == null) continue;
    final marks = SignalQuality.of(p, list).marks;
    for (var i = 0; i < list.length; i++) {
      if (marks[i] != ReadingMark.ok) continue;
      final value = list[i].value!;
      final bin =
          (list[i].receivedAt.millisecondsSinceEpoch - t0) ~/ width;
      final row = sums[bin] ??= {};
      final (sum, n) = row[p] ?? (0.0, 0);
      row[p] = (sum + value, n + 1);
      if (p == ObdParameter.rpm && value > 400 && engineStart == null) {
        engineStart = t0 + bin * width;
      }
    }
  }
  final end = samples.last.receivedAt.add(DriveWindow.width);
  final gaps = _gaps(events, end);
  final taps = [
    for (final e in events)
      if (e.type == TripEventType.ac) e,
  ];

  final windows = <DriveWindow>[];
  var previous = DrivingState.reading;
  double? lastSpeed;
  DateTime? lastStart;
  for (final bin in sums.keys.toList()..sort()) {
    final start = DateTime.fromMillisecondsSinceEpoch(
      t0 + bin * width,
      isUtc: true,
    );
    final stop = start.add(DriveWindow.width);
    if (gaps.any((g) => start.isBefore(g.$2) && stop.isAfter(g.$1))) continue;
    double? mean(ObdParameter p) {
      final cell = sums[bin]![p];
      return cell == null ? null : cell.$1 / cell.$2;
    }

    final speed = mean(ObdParameter.speed), rpm = mean(ObdParameter.rpm);
    var state = DrivingState.insufficient;
    if (speed != null && rpm != null) {
      state = evaluateState(
        speed: speed,
        rpm: rpm,
        load: mean(ObdParameter.load) ?? 0,
        throttle: mean(ObdParameter.throttle) ?? 0,
        acceleration:
            lastSpeed != null &&
                start.difference(lastStart!) == DriveWindow.width
            ? (speed - lastSpeed) / 3.6 / 5
            : 0,
        previous: previous,
      );
      previous = state;
      lastSpeed = speed;
      lastStart = start;
    }
    final tap = taps.where((e) => !e.at.isAfter(stop)).lastOrNull;
    final fuel = mean(ObdParameter.fuelSystem);
    windows.add(
      DriveWindow(
        start: start,
        values: [for (final s in Signal.values) mean(s.parameter)],
        ac: switch (tap?.value) {
          'on' => AcState.on,
          'off' => AcState.off,
          _ => AcState.unknown,
        },
        // 2 is closed loop; a window that saw a change counts as its majority.
        closedLoop: fuel == null ? null : fuel >= 1.5 && fuel <= 2.5,
        running: (rpm ?? 0) > 400,
        sinceStart: engineStart == null
            ? null
            : (start.millisecondsSinceEpoch - engineStart) / 1000,
        ambient: mean(ObdParameter.ambient),
        state: state,
      ),
    );
  }
  return windows;
}
