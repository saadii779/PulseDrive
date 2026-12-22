import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/main.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';

import 'fake_car.dart';
import 'test_services.dart';

const civicDraft = VehicleDraft(
  name: 'Civic',
  make: 'Honda',
  model: 'Civic',
  year: 2021,
  transmission: Transmission.automatic,
);

/// Pumps in small steps until [done] or the time limit, so the fake car's
/// timers and the database keep moving.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  Duration limit = const Duration(seconds: 10),
}) async {
  var waited = Duration.zero;
  while (!done() && waited < limit) {
    await tester.pump(const Duration(milliseconds: 50));
    waited += const Duration(milliseconds: 50);
  }
}

/// Disposal awaits stream cancellations that complete in the root zone, so it
/// runs on the real event loop rather than in the test's fake time.
Future<void> finish(WidgetTester tester, AppServices services) async {
  await tester.runAsync(services.dispose);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

/// Opens the whole app. Its long-lived services live outside the test's fake
/// time, so their timers do not count as left running.
Future<AppServices> pumpApp(
  WidgetTester tester, {
  AuthService? auth,
  FakeCar? car,
}) async {
  final services = (await tester.runAsync(
    () => testServices(auth: auth, car: car),
  ))!;
  addTearDown(services.dispose);
  await tester.pumpWidget(PulseDriveApp(services: services));
  return services;
}
