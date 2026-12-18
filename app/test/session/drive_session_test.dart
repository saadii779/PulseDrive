import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/obd/obd_controller.dart';
import 'package:pulsedrive/services/recording/trip_recorder.dart';
import 'package:pulsedrive/services/recording/trip_state_machine.dart';
import 'package:pulsedrive/services/session/drive_session.dart';
import 'package:pulsedrive/services/storage/trip_repository.dart';
import 'package:pulsedrive/services/storage/vehicle_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_car.dart';
import '../support/fakes.dart';
import '../support/test_db.dart';
import '../support/wait.dart';

const civicDraft = VehicleDraft(
  name: 'Civic',
  make: 'Honda',
  model: 'Civic',
  year: 2021,
  transmission: Transmission.automatic,
);
const altoDraft = VehicleDraft(
  name: 'Alto',
  make: 'Suzuki',
  model: 'Alto VXR',
  year: 2021,
  transmission: Transmission.manual,
);
const vinA = 'MAT39100000000000';
const vinB = 'JHMGE8H59DC012345';

void main() {
  late Database db;
  late VehicleRepository vehicles;
  late TripRepository trips;
  late FakeCar car;
  late ObdController obd;
  late TripRecorder recorder;
  late FakeBackgroundService service;
  late DriveSession session;

  setUp(() async {
    db = await openTestDb();
    vehicles = VehicleRepository(db);
    trips = TripRepository(db);
    car = FakeCar();
    obd = ObdController(transport: car, timings: fast);
    recorder = TripRecorder(
      obd: obd,
      trips: trips,
      location: FakeLocation(),
      rules: const TripRules(engineStopAfter: Duration(milliseconds: 200)),
      flushInterval: const Duration(milliseconds: 40),
      tickInterval: const Duration(milliseconds: 20),
    );
    service = FakeBackgroundService();
  });

  Future<DriveSession> open({
    SessionTimings timings = const SessionTimings(),
  }) async {
    session = DriveSession(
      obd: obd,
      recorder: recorder,
      vehicles: vehicles,
      service: service,
      timings: timings,
      observeLifecycle: false,
    );
    await session.load();
    return session;
  }

  tearDown(() async {
    session.dispose();
    recorder.dispose();
    await obd.disconnect();
    obd.dispose();
    await db.close();
  });

  Future<Vehicle> addAndSelect(VehicleDraft draft) async {
    final v = await session.addVehicle(draft);
    await session.selectVehicle(v.id);
    return v;
  }

  test('connect without a car throws', () async {
    await open();
    expect(
      () => session.connect(FakeCar.devices.first),
      throwsA(isA<StateError>()),
    );
    expect(service.calls, isEmpty);
  });

  test('connect starts the service first and remembers the adapter', () async {
    await open();
    final civic = await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    expect(service.calls.first, 'start');
    expect(service.texts.first, 'Connecting to adapter');
    await waitFor(() => session.selected?.adapterAddress != null);
    final saved = await vehicles.byId(civic.id);
    expect(saved?.adapterAddress, FakeCar.devices.first.address);
    expect(saved?.adapterName, 'OBDII');
  });

  test('first VIN is learned', () async {
    car.vin = vinA;
    await open();
    final civic = await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    await waitFor(() => session.selected?.vin != null);
    expect(session.selected?.vin, vinA);
    expect((await vehicles.byId(civic.id))?.vin, vinA);
    expect(session.vinConflict, isNull);
  });

  test('VIN of another saved car blocks recording', () async {
    car.vin = vinB;
    await open();
    await addAndSelect(civicDraft);
    final alto = await session.addVehicle(altoDraft);
    await vehicles.setVin(alto.id, vinB);
    await session.load();
    await session.connect(FakeCar.devices.first);
    await waitFor(() => session.vinConflict != null);
    expect(session.vinConflict?.vin, vinB);
    expect(session.vinConflict?.matching?.id, alto.id);
    expect(recorder.blocked, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(recorder.current, isNull);
  });

  test(
    'a VIN that matches no saved car also blocks when the car has another VIN',
    () async {
      car.vin = vinB;
      await open();
      final civic = await addAndSelect(civicDraft);
      await vehicles.setVin(civic.id, vinA);
      await session.load();
      await session.connect(FakeCar.devices.first);
      await waitFor(() => session.vinConflict != null);
      expect(session.vinConflict?.matching, isNull);
      await session.resolveVinConflict(switchToMatching: false);
      expect(recorder.blocked, isFalse);
      await waitFor(() => recorder.current != null);
      expect(recorder.current?.vehicleId, civic.id);
      expect(
        (await vehicles.byId(civic.id))?.vin,
        vinA,
        reason: 'not overwritten',
      );
    },
  );

  test('resolve by switching selects the matching car and unblocks', () async {
    car.vin = vinB;
    await open();
    await addAndSelect(civicDraft);
    final alto = await session.addVehicle(altoDraft);
    await vehicles.setVin(alto.id, vinB);
    await session.load();
    await session.connect(FakeCar.devices.first);
    await waitFor(() => session.vinConflict != null);
    await session.resolveVinConflict(switchToMatching: true);
    expect(session.selected?.id, alto.id);
    expect(session.vinConflict, isNull);
    expect(recorder.blocked, isFalse);
    await waitFor(() => recorder.current != null);
    expect(recorder.current?.vehicleId, alto.id);
  });

  test('no VIN means no conflict', () async {
    car.vin = null;
    await open();
    final civic = await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    await waitFor(() => recorder.current != null);
    expect(session.vinConflict, isNull);
    expect(recorder.current?.vehicleId, civic.id);
  });

  test('selectVehicle during a trip throws StateError', () async {
    await open();
    await addAndSelect(civicDraft);
    final alto = await session.addVehicle(altoDraft);
    await session.connect(FakeCar.devices.first);
    await waitFor(() => recorder.current != null);
    expect(() => session.selectVehicle(alto.id), throwsA(isA<StateError>()));
  });

  test('linger disconnects 2 min after engine off', () async {
    await open(
      timings: const SessionTimings(
        lingerAfterTrip: Duration(milliseconds: 200),
      ),
    );
    await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    await waitFor(() => recorder.current != null);
    car.rpm = 0;
    await waitFor(() => recorder.current == null);
    await session.tick();
    expect(obd.isConnected, isTrue, reason: 'linger has just started');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await session.tick();
    expect(obd.status, ObdConnectionStatus.disconnected);
    expect(service.calls.last, 'stop');
  });

  test('idle connection disconnects after the idle limit', () async {
    car.ignitionOn = false;
    await open(
      timings: const SessionTimings(idleLimit: Duration(milliseconds: 200)),
    );
    await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    expect(obd.status, ObdConnectionStatus.ecuAsleep);
    await session.tick();
    expect(obd.isConnected, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await session.tick();
    expect(obd.status, ObdConnectionStatus.disconnected);
    expect(service.running, isFalse);
  });

  test('notification text follows the state', () async {
    car.ignitionOn = false;
    await open();
    await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    await waitFor(
      () => service.texts.contains('Adapter connected · ignition off'),
    );
    car.ignitionOn = true;
    await waitFor(() => recorder.current != null);
    await waitFor(() => service.texts.contains('Recording trip · 0 min'));
    expect(service.texts, contains('Adapter connected · ignition off'));
    expect(service.texts, contains('Recording trip · 0 min'));
    expect(session.notificationText, 'Recording trip · 0 min');
  });

  test('autoConnect uses the saved adapter once per foreground', () async {
    await open();
    final civic = await addAndSelect(civicDraft);
    await vehicles.rememberAdapter(civic.id, FakeCar.devices.first);
    await session.load();
    await session.autoConnect();
    expect(obd.isConnected, isTrue);
    expect(obd.device?.address, FakeCar.devices.first.address);
    await session.disconnect();
    await session.autoConnect();
    expect(car.connectCount, 1, reason: 'already tried in this foreground');
    session.didChangeAppLifecycleState(AppLifecycleState.paused);
    session.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await waitFor(() => obd.isConnected);
    expect(car.connectCount, 2);
  });

  test('deleting the selected car clears selection', () async {
    await open();
    final civic = await addAndSelect(civicDraft);
    await session.deleteVehicle(civic.id);
    expect(session.selected, isNull);
    expect(session.vehicles, isEmpty);
    expect(recorder.vehicle, isNull);
  });

  test('the first car added is selected', () async {
    await open();
    final civic = await session.addVehicle(civicDraft);
    expect(session.selected?.id, civic.id);
    expect(recorder.vehicle?.id, civic.id);
  });

  test('a refused foreground service does not stop the connection', () async {
    service.failStart = true;
    await open();
    await addAndSelect(civicDraft);
    await session.connect(FakeCar.devices.first);
    expect(obd.isConnected, isTrue);
    await waitFor(() => recorder.current != null);
    expect(recorder.current, isNotNull);
    expect(session.backgroundUnavailable, isTrue);
  });
}
