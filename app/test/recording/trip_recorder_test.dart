import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/driving/driving_state.dart';
import 'package:pulsedrive/services/obd/obd_controller.dart';
import 'package:pulsedrive/services/recording/trip_recorder.dart';
import 'package:pulsedrive/services/recording/trip_state_machine.dart';
import 'package:pulsedrive/services/storage/trip_repository.dart';
import 'package:pulsedrive/services/storage/vehicle_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_car.dart';
import '../support/fakes.dart';
import '../support/test_db.dart';
import '../support/wait.dart';

const quickRules = TripRules(
  engineStopAfter: Duration(milliseconds: 200),
  adapterLostLimit: Duration(milliseconds: 300),
);

void main() {
  late Database db;
  late TripRepository repo;
  late Vehicle civic;
  late FakeCar car;
  late ObdController obd;
  late TripRecorder recorder;
  late FakeLocation location;

  setUp(() async {
    db = await openTestDb();
    repo = TripRepository(db);
    civic = await VehicleRepository(db).add(
      const VehicleDraft(
        name: 'Civic',
        make: 'Honda',
        model: 'Civic',
        year: 2021,
        transmission: Transmission.automatic,
      ),
    );
    car = FakeCar();
    obd = ObdController(transport: car, timings: fast);
    location = FakeLocation();
  });

  TripRecorder start({
    TripRepository? trips,
    bool withVehicle = true,
    TripRules rules = quickRules,
    Duration stateWindow = const Duration(milliseconds: 60),
  }) {
    recorder = TripRecorder(
      obd: obd,
      trips: trips ?? repo,
      location: location,
      rules: rules,
      flushInterval: const Duration(milliseconds: 40),
      tickInterval: const Duration(milliseconds: 20),
      stateWindow: stateWindow,
    );
    if (withVehicle) recorder.vehicle = civic;
    return recorder;
  }

  tearDown(() async {
    recorder.dispose();
    await obd.disconnect();
    obd.dispose();
    await db.close();
  });

  Future<Trip> waitForTrip() async {
    await waitFor(() => recorder.current != null);
    expect(recorder.current, isNotNull, reason: 'no trip started');
    return recorder.current!;
  }

  Future<Trip> waitForEnd(String id) async {
    await waitFor(() => recorder.current?.id != id);
    await recorder.flush();
    return repo.trip(id);
  }

  test('engine running starts a trip with pre-roll and AC unknown', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    expect(recorder.acState, AcState.unknown);
    expect(trip.vehicleId, civic.id);
    expect(trip.adapterName, 'OBDII');
    expect(trip.protocol, contains('CAN'));
    await recorder.flush();
    final stored = await repo.samples(trip.id);
    expect(stored.length, greaterThanOrEqualTo(3));
    expect(stored.first.pid, ObdParameter.rpm.pid);
    expect(stored.first.requestedAt, trip.startedAt);
  });

  test('no vehicle means no trip', () async {
    start().vehicle = null;
    await obd.connect(FakeCar.devices.first);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(recorder.current, isNull);
    expect(await repo.list(), isEmpty);
  });

  test('setAc writes an ac event', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await recorder.setAc(true);
    expect(recorder.acState, AcState.on);
    final events = [
      for (final e in await repo.events(trip.id))
        if (e.type != TripEventType.state) e,
    ];
    expect(events.single.type, TripEventType.ac);
    expect(events.single.value, 'on');
  });

  test('engine off stops with engineOff and stores distance', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    car.rpm = 0;
    final done = await waitForEnd(trip.id);
    expect(done.endReason, TripEndReason.engineOff);
    expect(done.distanceKm, greaterThan(0));
    expect(done.sampleCount, greaterThan(3));
  });

  test('resting voltage is stored on the first trip only', () async {
    car.ignitionOn = false;
    start();
    await obd.connect(FakeCar.devices.first);
    await waitFor(() => obd.restingVoltage != null);
    car.ignitionOn = true;
    final first = await waitForTrip();
    expect(first.restingVoltageV, 12.4);
    expect(first.restingVoltageAt, isNotNull);
    car.rpm = 0;
    await waitForEnd(first.id);
    car.rpm = 1726;
    final second = await waitForTrip();
    expect(second.id, isNot(first.id));
    expect(second.restingVoltageV, isNull);
  });

  test('second trip in one connection', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final first = await waitForTrip();
    await recorder.setAc(true);
    car.rpm = 0;
    final ended = await waitForEnd(first.id);
    car.rpm = 1726;
    final second = await waitForTrip();
    expect(recorder.acState, AcState.unknown);
    await recorder.flush();
    final stored = await repo.samples(second.id);
    expect(stored, isNotEmpty);
    expect(
      stored.first.receivedAt.isBefore(
        ended.endedAt!.subtract(const Duration(milliseconds: 100)),
      ),
      isFalse,
      reason: 'the second trip must not reuse readings from the first',
    );
  });

  test('adapter drop inside a trip records a gap and continues', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    car.dropConnection();
    await waitFor(() => obd.status == ObdConnectionStatus.reconnecting);
    await waitFor(() => obd.status == ObdConnectionStatus.ready);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await recorder.flush();
    expect(recorder.current?.id, trip.id);
    final types = [
      for (final e in await repo.events(trip.id))
        if (e.type != TripEventType.state) e.type,
    ];
    expect(types, [TripEventType.gapStart, TripEventType.gapEnd]);
  });

  test('bluetooth off mid-trip closes as adapter_lost', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    final droppedAt = DateTime.now();
    car
      ..refuseConnect = true
      ..dropConnection();
    final done = await waitForEnd(trip.id);
    expect(done.endReason, TripEndReason.adapterLost);
    expect(
      done.endedAt!.isAfter(droppedAt.add(const Duration(milliseconds: 50))),
      isFalse,
    );
  });

  test('storage error is reported and retried', () async {
    final failing = ThrowingTripRepository(db);
    start(trips: failing);
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await waitFor(() => failing.rejected.isNotEmpty);
    await recorder.flush();
    await waitFor(() => recorder.lastError == null);
    expect(recorder.lastError, isNull);
    await recorder.flush();
    final stored = await repo.samples(trip.id);
    String key(DateTime t, int pid) => '${t.millisecondsSinceEpoch}/$pid';
    final keys = {for (final s in stored) key(s.receivedAt, s.pid)};
    for (final lost in failing.rejected) {
      expect(keys, contains(key(lost.receivedAt, lost.parameter.pid)));
    }
  });

  test('storage error sets lastError', () async {
    final failing = ThrowingTripRepository(db, failures: 1000);
    start(trips: failing);
    await obd.connect(FakeCar.devices.first);
    await waitForTrip();
    await waitFor(() => recorder.lastError != null);
    expect(recorder.lastError, 'Could not save readings. Free some storage.');
  });

  test('user stop ends trip and does not restart while engine runs', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await recorder.stop();
    final done = await repo.trip(trip.id);
    expect(done.endReason, TripEndReason.user);
    expect(recorder.current, isNull);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(recorder.current, isNull);
    expect(await repo.list(), hasLength(1));
  });

  test('location is stored when available', () async {
    location.fix = const TripLocation(lat: 33.6844, lon: 73.0479);
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await waitFor(() => location.coarseCalls > 0);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await recorder.flush();
    final saved = await repo.trip(trip.id);
    expect(saved.location?.lat, 33.6844);
    expect(saved.location?.lon, 73.0479);
    expect(location.permissionRequests, 0, reason: 'never prompts in a trip');
  });

  test('tripEnded reports the reason', () async {
    start();
    final reasons = <TripEndReason>[];
    final sub = recorder.tripEnded.listen(reasons.add);
    await obd.connect(FakeCar.devices.first);
    await waitForTrip();
    await recorder.stop();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(reasons, [TripEndReason.user]);
    await sub.cancel();
  });

  ObdSample asLive(StoredSample s) => ObdSample(
    parameter: ObdParameter.values.firstWhere((p) => p.pid == s.pid),
    value: s.value,
    status: s.quality,
    requestedAt: s.requestedAt,
    receivedAt: s.receivedAt,
    latencyMs: s.latencyMs,
    source: s.ecuSource,
  );

  test('driving-state events match the saved readings', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await Future<void>.delayed(const Duration(milliseconds: 400));
    car.rpm = 0;
    final ended = await waitForEnd(trip.id);
    final events = [
      for (final e in await repo.events(ended.id))
        if (e.type == TripEventType.state) e,
    ];
    expect(events, isNotEmpty);

    final samples = await repo.samples(ended.id);
    final replay = DrivingStateTracker(width: const Duration(milliseconds: 60))
      ..restart(samples.first.receivedAt);
    final changes = <(DateTime, String)>[];
    void keep(StateWindow? w) {
      if (w == null) return;
      if (changes.isEmpty || changes.last.$2 != w.state.id) {
        changes.add((w.start, w.state.id));
      }
    }

    for (final s in samples) {
      keep(replay.add(asLive(s)));
    }
    keep(replay.close());
    expect([for (final e in events) (e.at, e.value)], changes);
    expect(events.first.value, DrivingState.cityCruising.id);
  });

  // The engine-light scan pauses polling at trip start; with quickRules that pause
  // can end a test trip before a label is tapped.
  const steadyRules = TripRules(
    engineStopAfter: Duration(seconds: 3),
    adapterLostLimit: Duration(milliseconds: 300),
  );

  test('label saves what was shown and what was true', () async {
    // Windows long enough to hold both rpm and speed every time.
    start(rules: steadyRules, stateWindow: const Duration(milliseconds: 400));
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await waitFor(
      () => recorder.drivingState.state == DrivingState.cityCruising,
    );
    // The passenger judged City. Whatever the app shows by the time they pick
    // an answer, the saved check is about what they saw.
    expect(
      await recorder.label(
        DrivingState.highwayCruising,
        shown: DrivingState.idling,
      ),
      isTrue,
    );
    await recorder.flush();
    final labels = [
      for (final e in await repo.events(trip.id))
        if (e.type == TripEventType.label) e.value,
    ];
    expect(labels, ['shown=idling;actual=highwayCruising']);
  });

  test('label while not recording saves nothing', () async {
    start(withVehicle: false);
    await obd.connect(FakeCar.devices.first);
    await waitFor(
      () => recorder.drivingState.state == DrivingState.cityCruising,
    );
    expect(recorder.drivingState.state, DrivingState.cityCruising);
    expect(
      await recorder.label(
        DrivingState.idling,
        shown: DrivingState.cityCruising,
      ),
      isFalse,
    );
    await recorder.flush();
    expect(await repo.list(), isEmpty);
  });

  test('scan is stored on the trip', () async {
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await waitFor(() => car.sent.contains('07'));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await recorder.flush();
    final saved = await repo.trip(trip.id);
    expect(saved.scanned, isTrue);
    expect(saved.milOn, isFalse);
    expect(saved.storedCodes, isEmpty);
    expect(saved.pendingCodes, isEmpty);
  });

  test('scan failure leaves columns null', () async {
    car.scanTimeout = true;
    start();
    await obd.connect(FakeCar.devices.first);
    final trip = await waitForTrip();
    await waitFor(() => car.sent.contains('03'));
    // The adapter needs a reconnect after the missed reply; the trip goes on.
    await waitFor(() => obd.status == ObdConnectionStatus.reconnecting);
    await waitFor(() => obd.status == ObdConnectionStatus.ready);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await recorder.flush();
    final saved = await repo.trip(trip.id);
    expect(recorder.current?.id, trip.id);
    expect(saved.milOn, isFalse);
    expect(saved.storedCodes, isNull);
    expect(saved.sampleCount, 0, reason: 'not finished yet');
    expect(await repo.samples(trip.id), isNotEmpty);
  });
}
