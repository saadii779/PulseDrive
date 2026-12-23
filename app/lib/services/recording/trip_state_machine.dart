import 'package:flutter/foundation.dart';

import '../../models/obd.dart';
import '../../models/trip.dart';

/// The numbers that decide when a trip starts and stops (design doc, section 4).
class TripRules {
  final double startRpm;
  final int startReadings;
  final Duration engineStopAfter;
  final Duration adapterLostLimit;
  final Duration preRoll;

  const TripRules({
    this.startRpm = 400,
    this.startReadings = 3,
    this.engineStopAfter = const Duration(seconds: 20),
    this.adapterLostLimit = const Duration(minutes: 3),
    this.preRoll = const Duration(seconds: 10),
  });
}

sealed class TripAction {
  const TripAction();
}

final class StartTrip extends TripAction {
  final DateTime at;
  final List<ObdSample> preRoll;
  const StartTrip(this.at, this.preRoll);
}

final class RecordSample extends TripAction {
  final ObdSample sample;
  const RecordSample(this.sample);
}

final class StopTrip extends TripAction {
  final DateTime at;
  final TripEndReason reason;
  const StopTrip(this.at, this.reason);
}

final class GapStart extends TripAction {
  final DateTime at;
  const GapStart(this.at);
}

final class GapEnd extends TripAction {
  final DateTime at;
  const GapEnd(this.at);
}

enum TripPhase { idle, recording, waitingForEngineStop }

/// Decides trips from readings, link changes and clock ticks. It has no timers and
/// no storage, so every rule can be tested without a phone or a car.
class TripStateMachine {
  TripStateMachine({this.rules = const TripRules()});

  final TripRules rules;
  TripPhase phase = TripPhase.idle;

  /// False while the car is not confirmed (no car chosen, or a VIN conflict).
  bool allowStart = true;

  LinkState _link = LinkState.closed;
  final List<ObdSample> _buffer = [];
  final List<ObdSample> _counted = [];
  DateTime? _lastEngineAt;
  DateTime? _lostAt;

  @visibleForTesting
  int get bufferLength => _buffer.length;

  static bool _isRpm(ObdSample s) => s.parameter == ObdParameter.rpm;
  static bool _valid(ObdSample s) =>
      s.status == ObdSampleStatus.valid && s.value != null;

  List<TripAction> onSample(ObdSample sample) {
    switch (phase) {
      case TripPhase.recording:
        if (_isRpm(sample) && _valid(sample) && sample.value! > 0) {
          _lastEngineAt = sample.receivedAt;
        }
        return [RecordSample(sample)];
      case TripPhase.waitingForEngineStop:
        _remember(sample);
        if (_isRpm(sample) && _valid(sample) && sample.value! <= 0) {
          _toIdle();
        }
        return const [];
      case TripPhase.idle:
        _remember(sample);
        if (!_isRpm(sample)) return const [];
        if (_valid(sample) && sample.value! > rules.startRpm) {
          _counted.add(sample);
        } else {
          _counted.clear();
        }
        if (_counted.length < rules.startReadings || !allowStart) {
          return const [];
        }
        final at = _counted.first.requestedAt;
        final cutoff = at.subtract(rules.preRoll);
        final preRoll = [
          for (final s in _buffer)
            if (!s.receivedAt.isBefore(cutoff)) s,
        ];
        phase = TripPhase.recording;
        _lastEngineAt = sample.receivedAt;
        _lostAt = null;
        _counted.clear();
        _buffer.clear();
        return [StartTrip(at, preRoll)];
    }
  }

  List<TripAction> onLink(LinkState state, DateTime at) {
    final previous = _link;
    _link = state;
    if (state == previous) return const [];
    switch (phase) {
      case TripPhase.waitingForEngineStop:
        if (state != LinkState.ecuAwake) _toIdle();
        return const [];
      case TripPhase.idle:
        if (state != LinkState.ecuAwake) _counted.clear();
        return const [];
      case TripPhase.recording:
        switch (state) {
          case LinkState.adapterLost:
            _lostAt = at;
            return [GapStart(at)];
          case LinkState.ecuAwake || LinkState.ecuAsleep:
            if (previous != LinkState.adapterLost) return const [];
            _lostAt = null;
            _lastEngineAt =
                at; // grace: the engine state is unknown until readings resume
            return [GapEnd(at)];
          case LinkState.closed:
            final lostAt = _lostAt;
            final stop = previous == LinkState.adapterLost && lostAt != null
                ? StopTrip(lostAt, TripEndReason.adapterLost)
                : StopTrip(at, TripEndReason.user);
            _toIdle();
            return [stop];
        }
    }
  }

  List<TripAction> onTick(DateTime now) {
    if (phase != TripPhase.recording) return const [];
    if (_link == LinkState.adapterLost) {
      final lostAt = _lostAt;
      if (lostAt != null && now.difference(lostAt) >= rules.adapterLostLimit) {
        _toIdle();
        return [StopTrip(lostAt, TripEndReason.adapterLost)];
      }
      return const [];
    }
    final last = _lastEngineAt;
    if (last != null && now.difference(last) >= rules.engineStopAfter) {
      _toIdle();
      return [StopTrip(now, TripEndReason.engineOff)];
    }
    return const [];
  }

  List<TripAction> stopByUser(DateTime at) {
    if (phase != TripPhase.recording) return const [];
    _toIdle();
    phase = TripPhase.waitingForEngineStop;
    return [StopTrip(at, TripEndReason.user)];
  }

  void _remember(ObdSample sample) {
    _buffer.add(sample);
    final cutoff = sample.receivedAt.subtract(rules.preRoll);
    _buffer.removeWhere((s) => s.receivedAt.isBefore(cutoff));
  }

  void _toIdle() {
    phase = TripPhase.idle;
    _counted.clear();
    _lastEngineAt = null;
    _lostAt = null;
  }
}
