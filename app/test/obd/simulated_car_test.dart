import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/obd/simulated_car.dart';
import 'package:pulsedrive/services/recording/trip_state_machine.dart';

import 'package:pulsedrive/core/app_services.dart';

import '../support/fake_car.dart';
import '../support/fakes.dart';
import '../support/test_db.dart';
import '../support/ui.dart';
import '../support/wait.dart';

void main() {
  AppServices? opened;
  late SimulatedCar simulated;

  Future<void> open({DateTime Function() clock = DateTime.now}) async {
    simulated = SimulatedCar(now: clock);
    final services = opened = await createAppServices(
      transport: SwitchingTransport(phone: FakeCar(), simulated: simulated),
      db: await openTestDb(),
      background: FakeBackgroundService(),
      location: FakeLocation(),
      timings: fast,
      rules: const TripRules(engineStopAfter: Duration(seconds: 2)),
      observeLifecycle: false,
      autoConnect: false,
    );
    await services.session.addVehicle(civicDraft);
  }

  tearDown(() async {
    await opened?.dispose();
    opened = null;
  });

  test('a simulated drive is recorded as a test trip', () async {
    // The clock runs 10 seconds ahead, so the engine is already on.
    var ahead = Duration.zero;
    await open(clock: () => DateTime.now().add(ahead));
    final services = opened!;
    await services.session.connect(SimulatedCar.device);
    expect(services.obd.status, ObdConnectionStatus.ready);
    expect(services.obd.supported, contains(ObdParameter.coolant));
    ahead = const Duration(seconds: 10);
    await waitFor(
      () => services.recorder.current != null,
      limit: const Duration(seconds: 15),
    );
    await services.recorder.stop();
    final trip = (await services.trips.list()).single;
    expect(trip.tag, TripTag.test);
    expect(trip.note, 'Simulated car');
    expect(trip.sampleCount, greaterThan(5));
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('the simulator is never saved as the car\'s adapter', () async {
    await open();
    final services = opened!;
    await services.session.connect(SimulatedCar.device);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(services.session.selected!.adapterAddress, isNull);
    await services.session.disconnect();
    await services.session.connect(FakeCar.devices.first);
    await waitFor(() => services.session.selected!.adapterAddress != null);
    expect(services.session.selected!.adapterAddress, isNotNull);
  });

  test('the route covers idle, town and highway', () {
    final speeds = [
      for (var s = 0; s < 190; s++) SimulatedCar.speedAt(s.toDouble()),
    ];
    expect(speeds.where((v) => v == 0).length, greaterThan(20));
    expect(speeds.any((v) => v > 85), isTrue);
    expect(SimulatedCar.rpmAt(2), 0);
    expect(SimulatedCar.rpmAt(10), greaterThan(600));
  });
}
