import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';

import '../support/fake_auth.dart';
import '../support/fake_car.dart';
import '../support/test_services.dart';
import '../support/ui.dart';
import '../support/wait.dart';

const _saad = AuthUser(id: 'saad', email: 'saad@example.com');

void main() {
  late AppServices services;
  tearDown(() => services.dispose());

  test('logging out saves the trip and hides the cars', () async {
    final auth = FakeAuthService(signedIn: _saad)..confirmsEmail = false;
    services = await testServices(auth: auth);
    final car = await services.session.addVehicle(civicDraft);
    await services.session.connect(FakeCar.devices.first);
    await waitFor(() => services.recorder.current != null);

    await auth.signOut();
    await waitFor(() => services.session.vehicles.isEmpty);
    expect(services.session.vehicles, isEmpty);
    expect(services.recorder.current, isNull);
    expect(services.obd.status, ObdConnectionStatus.disconnected);
    final trip = (await services.trips.list(vehicleId: car.id)).single;
    expect(trip.isOpen, isFalse);

    await auth.signUp(email: 'rubab@example.com', password: 'longpass1');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(services.session.vehicles, isEmpty);
  });

  test('cars added before there was an account go to the first one', () async {
    final auth = FakeAuthService()..confirmsEmail = false;
    services = await testServices(auth: auth);
    await services.session.addVehicle(civicDraft);
    await auth.signUp(email: 'saad@example.com', password: 'longpass1');
    await waitFor(() => services.vehicles.owner.isNotEmpty);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(services.session.vehicles.single.name, 'Civic');
  });
}
