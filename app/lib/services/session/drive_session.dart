import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../models/vehicle.dart';
import '../background/background_service.dart';
import '../obd/obd_controller.dart';
import '../recording/trip_recorder.dart';
import '../storage/vehicle_repository.dart';

/// When an idle connection is closed (design doc, section 1).
class SessionTimings {
  /// After the engine stops, keep the adapter this long for a quick restart.
  final Duration lingerAfterTrip;

  /// Connected but no trip at all for this long: disconnect, so neither the
  /// phone nor the car battery is drained by an idle adapter.
  final Duration idleLimit;

  const SessionTimings({
    this.lingerAfterTrip = const Duration(minutes: 2),
    this.idleLimit = const Duration(minutes: 10),
  });
}

/// The car's VIN does not match the selected car.
class VinConflict {
  final String vin;

  /// The saved car this VIN belongs to, or null when no saved car has it.
  final Vehicle? matching;
  const VinConflict({required this.vin, this.matching});
}

/// Ties the pieces of a drive together: the selected car, the VIN check, the
/// foreground service and its notification, auto-connect, and closing idle
/// connections.
class DriveSession extends ChangeNotifier with WidgetsBindingObserver {
  DriveSession({
    required this.obd,
    required this.recorder,
    required VehicleRepository vehicles,
    required this.service,
    this.timings = const SessionTimings(),
    this.observeLifecycle = true,
    this.now = DateTime.now,
  }) : cars = vehicles {
    obd.addListener(_onObd);
    recorder.addListener(_onRecorder);
    _endedSub = recorder.tripEnded.listen(_onTripEnded);
    if (observeLifecycle) WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
  }

  final ObdController obd;
  final TripRecorder recorder;

  /// The saved cars. (The constructor takes it as `vehicles`.)
  final VehicleRepository cars;
  final BackgroundService service;
  final SessionTimings timings;
  final bool observeLifecycle;
  final DateTime Function() now;

  late final StreamSubscription<TripEndReason> _endedSub;
  late final Timer _timer;
  bool _disposed = false;

  List<Vehicle> _vehicles = [];
  Vehicle? _selected;
  VinConflict? _vinConflict;

  ObdConnectionStatus _lastStatus = ObdConnectionStatus.disconnected;
  bool _serviceRunning = false;
  String? _lastText;
  int? _vinCheckedFor;
  int? _rememberedFor;
  bool _autoTried = false;

  /// Since when the connection has had no trip running.
  DateTime? _quietSince;
  TripEndReason? _lastEnd;

  /// True when Android refused the foreground service for this connection:
  /// recording then continues only while the app stays open.
  bool backgroundUnavailable = false;

  List<Vehicle> get vehicles => List.unmodifiable(_vehicles);
  Vehicle? get selected => _selected;
  VinConflict? get vinConflict => _vinConflict;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    _vehicles = await cars.all();
    final id = await cars.selectedId();
    _selected = _find(id);
    recorder.vehicle = _selected;
    _changed();
  }

  Vehicle? _find(String? id) {
    if (id == null) return null;
    for (final v in _vehicles) {
      if (v.id == id) return v;
    }
    return null;
  }

  Future<void> _reload() async {
    _vehicles = await cars.all();
    _selected = _find(_selected?.id);
    recorder.vehicle = _selected;
    _changed();
  }

  /// The car cannot change during a trip: its readings would go to the wrong car.
  Future<void> selectVehicle(String id) async {
    if (recorder.current != null) {
      throw StateError('Stop the trip before switching car.');
    }
    await cars.select(id);
    _selected = _find(id) ?? await cars.byId(id);
    recorder.vehicle = _selected;
    _changed();
    final vin = obd.vin;
    if (vin != null && obd.isConnected) {
      _vinConflict = null;
      await _checkVin(vin);
    }
  }

  Future<Vehicle> addVehicle(VehicleDraft draft) async {
    final vehicle = await cars.add(draft);
    await _reload();
    if (_selected == null) await selectVehicle(vehicle.id);
    return vehicle;
  }

  Future<void> updateVehicle(Vehicle vehicle) async {
    await cars.update(vehicle);
    await _reload();
  }

  /// Throws [VehicleInUseException] when the car still has trips.
  Future<void> deleteVehicle(String id) async {
    await cars.delete(id);
    if (_selected?.id == id) _selected = null;
    await _reload();
  }

  /// Starts the foreground service first, while the app is in front, then
  /// connects. Throws [StateError] when no car is selected.
  Future<void> connect(ObdDevice device) async {
    if (_selected == null) throw StateError('Choose a car first');
    if (_selected!.demo && !device.isSimulated) {
      // A real drive saved under the pretend car would be lost to its own car.
      throw StateError('Choose your own car first');
    }
    _vinConflict = null;
    recorder.blocked = false;
    _vinCheckedFor = null;
    _lastEnd = null;
    _quietSince = null;
    _lastText = 'Connecting to adapter';
    try {
      await service.start(_lastText!);
      _serviceRunning = true;
      backgroundUnavailable = false;
    } catch (_) {
      // Android can refuse (a revoked permission, or the app not in front).
      // Recording still works while the app stays open; the screen says so.
      _serviceRunning = false;
      backgroundUnavailable = true;
    }
    _changed();
    await obd.connect(device);
  }

  Future<void> autoConnect() async {
    final car = _selected;
    final address = car?.adapterAddress;
    if (_autoTried || car == null || address == null) return;
    if (obd.status != ObdConnectionStatus.disconnected &&
        obd.status != ObdConnectionStatus.error) {
      return;
    }
    _autoTried = true;
    await connect(
      ObdDevice(name: car.adapterName ?? 'Saved adapter', address: address),
    );
  }

  Future<void> disconnect() => obd.disconnect();

  /// Another account logged in, or this one logged out. The running trip is
  /// saved for the account that drove it before the cars change.
  Future<void> setOwner(String owner) async {
    if (owner == cars.owner) return;
    if (recorder.current != null) await recorder.stop();
    if (obd.status != ObdConnectionStatus.disconnected) await obd.disconnect();
    await cars.setOwner(owner);
    _autoTried = false;
    await load();
  }

  /// Option "switch" selects the car the VIN belongs to; "record anyway" keeps the
  /// selected car for this connection only and does not save the VIN.
  Future<void> resolveVinConflict({required bool switchToMatching}) async {
    final conflict = _vinConflict;
    if (conflict == null) return;
    _vinConflict = null;
    if (switchToMatching && conflict.matching != null) {
      await cars.select(conflict.matching!.id);
      _selected = _find(conflict.matching!.id) ?? conflict.matching;
      recorder.vehicle = _selected;
    }
    recorder.blocked = false;
    _changed();
  }

  String get notificationText {
    final trip = recorder.current;
    if (trip != null &&
        (obd.status == ObdConnectionStatus.ready ||
            obd.status == ObdConnectionStatus.ecuAsleep)) {
      final minutes = now().difference(trip.startedAt).inMinutes;
      return 'Recording trip · ${minutes < 0 ? 0 : minutes} min';
    }
    return switch (obd.status) {
      ObdConnectionStatus.connecting ||
      ObdConnectionStatus.initializing => 'Connecting to adapter',
      ObdConnectionStatus.ecuAsleep => 'Adapter connected · ignition off',
      ObdConnectionStatus.ready => 'Connected · waiting for engine',
      ObdConnectionStatus.reconnecting => 'Adapter lost · reconnecting',
      ObdConnectionStatus.disconnected ||
      ObdConnectionStatus.error => 'Disconnected',
    };
  }

  void _onObd() {
    final status = obd.status;
    final changed = status != _lastStatus;
    _lastStatus = status;
    if (changed) {
      if (obd.isConnected) {
        _quietSince ??= now();
        final car = _selected;
        final device = obd.device;
        if (car != null &&
            device != null &&
            !device.isSimulated &&
            _rememberedFor != obd.connectionId) {
          _rememberedFor = obd.connectionId;
          unawaited(_remember(car, device));
        }
      }
      if (status == ObdConnectionStatus.disconnected ||
          status == ObdConnectionStatus.error) {
        if (_serviceRunning) {
          _serviceRunning = false;
          _lastText = null;
          unawaited(service.stop().catchError((Object _) {}));
        }
        _quietSince = null;
        _lastEnd = null;
        _vinConflict = null;
        recorder.blocked = false;
      }
    }
    final vin = obd.vin;
    if (vin != null && _vinCheckedFor != obd.connectionId) {
      _vinCheckedFor = obd.connectionId;
      // Hold recording until the VIN has been compared with the saved cars.
      recorder.blocked = true;
      unawaited(_checkVin(vin));
    }
    _refreshNotification();
    if (changed) _changed();
  }

  Future<void> _remember(Vehicle car, ObdDevice device) async {
    await cars.rememberAdapter(car.id, device);
    await _reload();
  }

  Future<void> _checkVin(String vin) async {
    final car = _selected;
    if (car == null) {
      recorder.blocked = false;
      return;
    }
    if (car.vin == vin) {
      recorder.blocked = false;
      return;
    }
    final owner = await cars.byVin(vin);
    if (car.vin == null && owner == null) {
      await cars.setVin(car.id, vin);
      await _reload();
      recorder.blocked = false;
      return;
    }
    _vinConflict = VinConflict(
      vin: vin,
      matching: owner?.id == car.id ? null : owner,
    );
    recorder.blocked = true;
    _changed();
  }

  void _onRecorder() {
    if (recorder.current != null) {
      _quietSince = null;
      _lastEnd = null;
    } else if (obd.isConnected) {
      _quietSince ??= now();
    }
    _refreshNotification();
    _changed();
  }

  void _onTripEnded(TripEndReason reason) {
    _lastEnd = reason;
    _quietSince = now();
  }

  /// Closes a connection that has been quiet for too long, and refreshes the
  /// minutes in the notification.
  @visibleForTesting
  Future<void> tick() async {
    _refreshNotification();
    final since = _quietSince;
    if (since == null || recorder.current != null || !obd.isConnected) return;
    final limit = _lastEnd == TripEndReason.engineOff
        ? timings.lingerAfterTrip
        : timings.idleLimit;
    if (now().difference(since) >= limit) await disconnect();
  }

  void _refreshNotification() {
    if (!_serviceRunning) return;
    final text = notificationText;
    if (text == _lastText) return;
    _lastText = text;
    unawaited(service.update(text).catchError((Object _) {}));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(autoConnect());
      case AppLifecycleState.paused:
        _autoTried = false;
      default:
        break;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer.cancel();
    obd.removeListener(_onObd);
    recorder.removeListener(_onRecorder);
    unawaited(_endedSub.cancel());
    if (observeLifecycle) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
