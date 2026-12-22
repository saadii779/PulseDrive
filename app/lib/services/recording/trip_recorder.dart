import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/app_info.dart';
import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../models/vehicle.dart';
import '../driving/driving_state.dart';
import '../location/location_provider.dart';
import '../obd/obd_controller.dart';
import '../storage/trip_repository.dart';
import 'trip_state_machine.dart';

/// Carries out the trip state machine's decisions: creates trips, saves readings
/// once a second, records AC changes and connection gaps, and closes trips.
class TripRecorder extends ChangeNotifier {
  TripRecorder({
    required this.obd,
    required this.trips,
    required this.location,
    TripRules rules = const TripRules(),
    this.now = DateTime.now,
    Duration flushInterval = const Duration(seconds: 1),
    Duration tickInterval = const Duration(seconds: 1),
    Duration stateWindow = const Duration(seconds: 5),
  }) : _machine = TripStateMachine(rules: rules),
       _states = DrivingStateTracker(width: stateWindow) {
    _machine.allowStart = false;
    _sampleSub = obd.sampleStream.listen(_onSample);
    _linkSub = obd.linkStream.listen((link) {
      _handle(_machine.onLink(link, now()));
      final lost = link == LinkState.adapterLost || link == LinkState.closed;
      if (!_tripActive && lost) _states.restart();
    });
    _flushTimer = Timer.periodic(flushInterval, (_) => unawaited(flush()));
    _tickTimer = Timer.periodic(tickInterval, (_) => unawaited(tick()));
  }

  static const saveError = 'Could not save readings. Free some storage.';

  final ObdController obd;
  final TripRepository trips;
  final LocationProvider location;
  final TripStateMachine _machine;

  /// Training's 5-second windows and Arslan's rules, live (driving_state.dart).
  final DrivingStateTracker _states;
  bool _tripActive = false;
  DrivingState? _savedState;

  /// The clock; tests may replace it.
  final DateTime Function() now;
  late final StreamSubscription<ObdSample> _sampleSub;
  late final StreamSubscription<LinkState> _linkSub;
  late final Timer _flushTimer;
  late final Timer _tickTimer;
  final _ended = StreamController<TripEndReason>.broadcast();

  Vehicle? _vehicle;
  bool _blocked = false;
  bool _disposed = false;

  /// The trip being recorded, or null.
  Trip? current;
  AcState acState = AcState.unknown;
  String? lastError;

  /// Each StartTrip gets a sequence number at once, so readings that arrive before
  /// the database has created the trip still go to the right trip.
  int _seq = 0;
  final Map<int, List<ObdSample>> _pending = {};
  final Map<int, String> _ids = {};
  int? _restingUsedFor;
  Future<void> _chain = Future.value();

  Vehicle? get vehicle => _vehicle;
  set vehicle(Vehicle? value) {
    _vehicle = value;
    _updateAllow();
  }

  /// True while a VIN conflict is unresolved.
  bool get blocked => _blocked;
  set blocked(bool value) {
    _blocked = value;
    _updateAllow();
  }

  bool get isRecording => current != null;

  /// The driving state to show now.
  StateSnapshot get drivingState => _states.snapshot(now());

  /// A passenger's check: [shown] is the state they judged (taken when they
  /// tapped, since the screen may change while they choose), [actual] what the
  /// car was doing. Saved only during a trip; returns whether it was saved.
  Future<bool> label(DrivingState actual, {required DrivingState shown}) async {
    if (!_tripActive) return false;
    final seq = _seq;
    final at = now().toUtc();
    await _enqueue(
      () => _event(
        seq,
        TripEvent(
          at: at,
          type: TripEventType.label,
          value: 'shown=${shown.id};actual=${actual.id}',
        ),
      ),
    );
    return true;
  }

  void _onSample(ObdSample sample) {
    final actions = _machine.onSample(sample);
    final start = actions.whereType<StartTrip>().firstOrNull;
    _handle(actions);
    if (start == null) {
      _window(_states.add(sample));
      return;
    }
    // Training counts windows from the trip's first reading, pre-roll included.
    final readings = start.preRoll.isEmpty ? [sample] : start.preRoll;
    _states.restart(readings.first.receivedAt);
    for (final s in readings) {
      _window(_states.add(s));
    }
  }

  /// A window closed: show it, and during a trip save the state when it changes.
  void _window(StateWindow? window) {
    if (window == null) return;
    if (_tripActive && window.state != _savedState) {
      _savedState = window.state;
      final seq = _seq;
      _enqueue(
        () => _event(
          seq,
          TripEvent(
            at: window.start,
            type: TripEventType.state,
            value: window.state.id,
          ),
        ),
      );
    }
    _changed();
  }

  Stream<TripEndReason> get tripEnded => _ended.stream;

  void _updateAllow() {
    _machine.allowStart = _vehicle != null && !_blocked;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _handle(List<TripAction> actions) {
    for (final action in actions) {
      switch (action) {
        case RecordSample(:final sample):
          (_pending[_seq] ??= []).add(sample);
        case StartTrip():
          _tripActive = true;
          _savedState = null;
          final seq = ++_seq;
          _pending[seq] = [...action.preRoll];
          _enqueue(() => _start(seq, action));
        case StopTrip():
          _window(_states.close());
          _tripActive = false;
          _states.restart();
          final seq = _seq;
          _enqueue(() => _stop(seq, action));
        case GapStart(:final at):
          _states.gapStart(at);
          final seq = _seq;
          _enqueue(
            () => _event(seq, TripEvent(at: at, type: TripEventType.gapStart)),
          );
        case GapEnd(:final at):
          _states.gapEnd(at);
          final seq = _seq;
          _enqueue(
            () => _event(seq, TripEvent(at: at, type: TripEventType.gapEnd)),
          );
      }
    }
  }

  /// Database work runs one operation at a time, in the order decided.
  Future<void> _enqueue(Future<void> Function() operation) {
    _chain = _chain.then((_) async {
      if (_disposed) return;
      try {
        await operation();
      } catch (_) {
        lastError = saveError;
        _changed();
      }
    });
    return _chain;
  }

  @visibleForTesting
  Future<void> tick() {
    _handle(_machine.onTick(now()));
    return _chain;
  }

  @visibleForTesting
  Future<void> flush() => _enqueue(_flushAll);

  /// Ends the trip now. A new one starts only after the engine has stopped once.
  Future<void> stop() {
    _handle(_machine.stopByUser(now()));
    return _chain;
  }

  Future<void> setAc(bool on) async {
    if (current == null) return;
    acState = on ? AcState.on : AcState.off;
    _changed();
    final seq = _seq;
    final at = now().toUtc();
    await _enqueue(
      () => _event(
        seq,
        TripEvent(at: at, type: TripEventType.ac, value: on ? 'on' : 'off'),
      ),
    );
  }

  Future<void> _start(int seq, StartTrip action) async {
    final car = _vehicle;
    if (car == null) return;
    final resting = obd.restingVoltage;
    final firstOfConnection = _restingUsedFor != obd.connectionId;
    _restingUsedFor = obd.connectionId;
    final useResting =
        firstOfConnection &&
        resting != null &&
        resting.value != null &&
        !resting.receivedAt.isAfter(action.at);
    final trip = await trips.start(
      TripStart(
        vehicleId: car.id,
        adapterName: obd.device?.name ?? 'Adapter',
        adapterIdentity: obd.adapterIdentity,
        protocol: obd.protocol,
        ecuSource: obd.ecuSource,
        supportedPids: obd.supportedPids.toList()..sort(),
        startedAt: action.at,
        tzOffsetMin: now().timeZoneOffset.inMinutes,
        restingVoltageV: useResting ? resting.value : null,
        restingVoltageAt: useResting ? resting.receivedAt : null,
        appVersion: kAppVersion,
      ),
    );
    // Before anything else can fail: a pretend drive must never teach the car.
    if (obd.device?.isSimulated ?? false) {
      await trips.updateNotes(
        trip.id,
        tag: TripTag.test,
        note: 'Simulated car',
      );
    }
    _ids[seq] = trip.id;
    current = trip;
    acState = AcState.unknown;
    _changed();
    unawaited(_locate(seq));
    unawaited(_scan(seq));
  }

  /// Engine light and trouble codes at the trip start, so the training pipeline
  /// can leave out trips recorded while the car already had a fault.
  Future<void> _scan(int seq) async {
    final scan = await obd.scanDtc();
    if (_disposed) return;
    final nothingRead =
        scan.milOn == null && scan.stored == null && scan.pending == null;
    if (nothingRead) return; // stays "not checked"
    await _enqueue(() async {
      final id = _ids[seq];
      if (id != null) await trips.setScan(id, scan);
    });
  }

  Future<void> _locate(int seq) async {
    final fix = await location.coarse();
    if (fix == null || _disposed) return;
    await _enqueue(() async {
      final id = _ids[seq];
      if (id != null) await trips.setLocation(id, fix);
    });
  }

  Future<void> _stop(int seq, StopTrip action) async {
    await _flushSeq(seq);
    final id = _ids[seq];
    if (id == null) return;
    await trips.finish(id, endedAt: action.at, reason: action.reason);
    if (current?.id == id) {
      current = null;
      acState = AcState.unknown;
      _changed();
    }
    if (!_disposed) _ended.add(action.reason);
  }

  Future<void> _event(int seq, TripEvent event) async {
    final id = _ids[seq];
    if (id != null) await trips.addEvent(id, event);
  }

  Future<void> _flushAll() async {
    for (final seq in _pending.keys.toList()) {
      await _flushSeq(seq);
    }
  }

  /// Saves the readings waiting for one trip. On failure they stay queued and the
  /// next flush tries again, so a full disk does not silently lose data.
  Future<void> _flushSeq(int seq) async {
    final id = _ids[seq];
    final waiting = _pending[seq];
    if (id == null || waiting == null || waiting.isEmpty) return;
    final batch = List<ObdSample>.of(waiting);
    try {
      await trips.appendSamples(id, batch);
    } catch (_) {
      lastError = saveError;
      _changed();
      return;
    }
    waiting.removeRange(0, batch.length);
    if (waiting.isEmpty && seq != _seq) _pending.remove(seq);
    if (lastError != null) {
      lastError = null;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _flushTimer.cancel();
    _tickTimer.cancel();
    unawaited(_sampleSub.cancel());
    unawaited(_linkSub.cancel());
    unawaited(_ended.close());
    super.dispose();
  }
}
