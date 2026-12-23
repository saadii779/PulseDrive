import 'dart:io';

import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';
import 'package:pulsedrive/services/health/weather.dart';
import 'package:pulsedrive/services/recording/trip_state_machine.dart';
import 'package:pulsedrive/services/session/drive_session.dart';

import 'fake_car.dart';
import 'fakes.dart';
import 'test_db.dart';
import 'wait.dart';

/// The whole app wired to a fake car, an in-memory database and fake platform
/// services. Works inside `testWidgets`.
Future<AppServices> testServices({
  FakeCar? car,
  FakeBackgroundService? background,
  FakeLocation? location,
  List<List<String>>? shared,
  AuthService? auth,
  WeatherSource? weather,
  bool isolates = false,
  Duration stateWindow = const Duration(seconds: 5),
}) async => createAppServices(
  transport: car ?? FakeCar(),
  db: await openTestDb(),
  background: background ?? FakeBackgroundService(),
  location: location ?? FakeLocation(),
  auth: auth,
  timings: fast,
  rules: const TripRules(engineStopAfter: Duration(seconds: 2)),
  stateWindow: stateWindow,
  sessionTimings: const SessionTimings(),
  observeLifecycle: false,
  autoConnect: false,
  weather: weather ?? FakeWeather(),
  isolates: isolates,
  share: (paths) async => shared?.add(paths),
  tempDir: () async => Directory.systemTemp.createTempSync('pulsedrive_test'),
);
