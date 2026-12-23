import 'dart:async';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import '../models/obd.dart';
import '../services/auth/auth_service.dart';
import '../services/background/background_service.dart';
import '../services/export/trip_exporter.dart';
import '../services/health/learning_service.dart';
import '../services/health/weather.dart';
import '../services/location/location_provider.dart';
import '../services/obd/bluetooth_transport.dart';
import '../services/obd/obd_controller.dart';
import '../services/obd/simulated_car.dart';
import '../services/recording/trip_recorder.dart';
import '../services/recording/trip_state_machine.dart';
import '../services/session/drive_session.dart';
import '../services/storage/health_repository.dart';
import '../services/storage/pulse_database.dart';
import '../services/storage/trip_repository.dart';
import '../services/storage/vehicle_repository.dart';

/// Every long-lived object of the app, created once at start-up.
class AppServices {
  AppServices({
    required this.db,
    required this.obd,
    required this.recorder,
    required this.session,
    required this.learning,
    required this.trips,
    required this.vehicles,
    required this.exporter,
    required this.background,
    required this.location,
    required this.auth,
  });

  final Database db;
  final ObdController obd;
  final TripRecorder recorder;
  final DriveSession session;
  final LearningService learning;
  final TripRepository trips;
  final VehicleRepository vehicles;
  final TripExporter exporter;
  final BackgroundService background;
  final LocationProvider location;
  final AuthService auth;

  Future<void> dispose() async {
    auth.dispose();
    learning.dispose();
    session.dispose();
    recorder.dispose();
    await obd.disconnect();
    obd.dispose();
    await db.close();
  }
}

/// Opens the database, closes trips a killed app left open, and loads the cars.
/// Tests pass fakes for the Bluetooth transport and the platform services.
Future<AppServices> createAppServices({
  BluetoothTransport? transport,
  Database? db,
  BackgroundService? background,
  LocationProvider? location,
  AuthService? auth,
  ObdTimings timings = const ObdTimings(),
  TripRules rules = const TripRules(),
  Duration stateWindow = const Duration(seconds: 5),
  SessionTimings sessionTimings = const SessionTimings(),
  bool observeLifecycle = true,
  bool autoConnect = true,
  WeatherSource weather = const OpenMeteo(),
  bool isolates = true,
  Future<void> Function(List<String> paths)? share,
  Future<Directory> Function()? tempDir,
}) async {
  final database = db ?? await PulseDatabase.open();
  final trips = TripRepository(database);
  final vehicles = VehicleRepository(database);
  await trips.recoverInterrupted();
  final places = location ?? const GeolocatorLocationProvider();
  final service = background ?? const AndroidBackgroundService();
  final obd = ObdController(
    transport:
        transport ?? SwitchingTransport(phone: MobileBluetoothTransport()),
    timings: timings,
  );
  final recorder = TripRecorder(
    obd: obd,
    trips: trips,
    location: places,
    rules: rules,
    stateWindow: stateWindow,
  );
  final session = DriveSession(
    obd: obd,
    recorder: recorder,
    vehicles: vehicles,
    service: service,
    timings: sessionTimings,
    observeLifecycle: observeLifecycle,
  );
  final account = auth ?? DisabledAuthService();
  // Account changes run one after another; each saves the running trip first.
  var changes = Future<void>.value();
  Future<void> followAccount() => changes = changes.then((_) async {
    await session.setOwner(account.user?.id ?? '');
    if (autoConnect) await session.autoConnect();
  });
  account.addListener(followAccount);
  await vehicles.setOwner(account.user?.id ?? '');
  await session.load();
  if (autoConnect) unawaited(session.autoConnect());
  return AppServices(
    db: database,
    obd: obd,
    recorder: recorder,
    session: session,
    learning: LearningService(
      session: session,
      trips: trips,
      store: HealthRepository(database),
      weather: weather,
      background: isolates,
    ),
    trips: trips,
    vehicles: vehicles,
    exporter: TripExporter(
      trips: trips,
      vehicles: vehicles,
      share: share,
      tempDir: tempDir,
    ),
    background: service,
    location: places,
    auth: account,
  );
}
