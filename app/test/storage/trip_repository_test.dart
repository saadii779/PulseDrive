import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/storage/trip_repository.dart';
import 'package:pulsedrive/services/storage/vehicle_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/test_db.dart';

final t0 = DateTime.utc(2026, 12, 10, 8);

ObdSample sample(ObdParameter p, double? value, DateTime at) => ObdSample(
  parameter: p,
  value: value,
  status: ObdSampleStatus.valid,
  requestedAt: at.subtract(const Duration(milliseconds: 40)),
  receivedAt: at,
  latencyMs: 40,
  source: p.isAdapterCommand ? 'adapter' : '7E8',
);

StoredSample speed(double kmh, DateTime at) => StoredSample(
  pid: 0x0D,
  value: kmh,
  quality: ObdSampleStatus.valid,
  requestedAt: at,
  receivedAt: at,
  latencyMs: 30,
);

void main() {
  late Database db;
  late TripRepository trips;
  late String carId;

  setUp(() async {
    db = await openTestDb();
    trips = TripRepository(db);
    carId = (await VehicleRepository(db).add(
      const VehicleDraft(
        name: 'Civic',
        make: 'Honda',
        model: 'Civic',
        year: 2021,
        transmission: Transmission.automatic,
      ),
    )).id;
  });

  tearDown(() => db.close());

  TripStart startAt(DateTime at) => TripStart(
    vehicleId: carId,
    adapterName: 'OBDII',
    adapterIdentity: 'ELM327 v1.5',
    protocol: 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
    ecuSource: '7E8',
    supportedPids: const [0x0C, 0x0D, 0x05],
    startedAt: at,
    tzOffsetMin: 300,
    appVersion: '0.3.0',
  );

  Future<int> count(String table) async =>
      (await db.rawQuery('SELECT count(*) AS n FROM $table')).single['n']!
          as int;

  test('start, append, finish stores counts and distance', () async {
    final trip = await trips.start(startAt(t0));
    expect(trip.isOpen, isTrue);
    await trips.appendSamples(trip.id, [
      for (var i = 0; i <= 10; i++)
        sample(ObdParameter.speed, 36, t0.add(Duration(seconds: i))),
    ]);
    final done = await trips.finish(
      trip.id,
      endedAt: t0.add(const Duration(seconds: 10)),
      reason: TripEndReason.engineOff,
    );
    expect(done.sampleCount, 11);
    expect(done.distanceKm, closeTo(0.1, 0.001));
    expect(done.endReason, TripEndReason.engineOff);
    expect(done.isOpen, isFalse);
    expect(done.supportedPids, [0x0C, 0x0D, 0x05]);
    expect(done.tzOffsetMin, 300);
  });

  test('distance skips gaps over 5 s', () {
    final km = distanceKm([
      speed(36, t0),
      speed(36, t0.add(const Duration(seconds: 1))),
      speed(36, t0.add(const Duration(seconds: 10))),
    ]);
    expect(km, closeTo(0.01, 0.0001));
  });

  test('recoverInterrupted closes an open trip at its last sample', () async {
    final trip = await trips.start(startAt(t0));
    final last = t0.add(const Duration(seconds: 42));
    await trips.appendSamples(trip.id, [
      sample(ObdParameter.rpm, 800, t0.add(const Duration(seconds: 1))),
      sample(ObdParameter.rpm, 900, last),
    ]);
    expect(await trips.recoverInterrupted(), 1);
    final closed = await trips.trip(trip.id);
    expect(closed.endedAt, last);
    expect(closed.endReason, TripEndReason.interrupted);
    expect(closed.sampleCount, 2);
    expect(await trips.recoverInterrupted(), 0);
  });

  test('recoverInterrupted with no samples ends at startedAt', () async {
    final trip = await trips.start(startAt(t0));
    await trips.recoverInterrupted();
    final closed = await trips.trip(trip.id);
    expect(closed.endedAt, t0);
    expect(closed.duration, Duration.zero);
  });

  test('list is newest first and counts AC events', () async {
    final older = await trips.start(startAt(t0));
    final newer = await trips.start(startAt(t0.add(const Duration(hours: 1))));
    for (final value in ['on', 'off', 'on']) {
      await trips.addEvent(
        newer.id,
        TripEvent(at: t0, type: TripEventType.ac, value: value),
      );
    }
    await trips.addEvent(
      newer.id,
      TripEvent(at: t0, type: TripEventType.gapStart),
    );
    final listed = await trips.list();
    expect(listed.map((t) => t.id), [newer.id, older.id]);
    expect(listed.first.acEventCount, 3);
    expect(listed.last.acEventCount, 0);
    expect(await trips.list(vehicleId: 'nobody'), isEmpty);
    final events = await trips.events(newer.id);
    expect(events.map((e) => e.type), [
      TripEventType.ac,
      TripEventType.ac,
      TripEventType.ac,
      TripEventType.gapStart,
    ]);
  });

  test('sampleCounts groups by pid including ATRV as -1', () async {
    final trip = await trips.start(startAt(t0));
    await trips.appendSamples(trip.id, [
      sample(ObdParameter.rpm, 800, t0),
      sample(ObdParameter.rpm, 820, t0.add(const Duration(seconds: 1))),
      sample(ObdParameter.batteryVoltage, 14.1, t0),
    ]);
    expect(await trips.sampleCounts(trip.id), {0x0C: 2, -1: 1});
    final stored = await trips.samples(trip.id);
    expect(stored.first.pid, anyOf(0x0C, -1));
    expect(stored.last.receivedAt, t0.add(const Duration(seconds: 1)));
  });

  test('samplesOf returns one signal in time order', () async {
    final trip = await trips.start(startAt(t0));
    await trips.appendSamples(trip.id, [
      sample(ObdParameter.rpm, 820, t0.add(const Duration(seconds: 2))),
      sample(ObdParameter.batteryVoltage, 14.1, t0),
      sample(ObdParameter.rpm, 800, t0),
    ]);
    final rpm = await trips.samplesOf(trip.id, ObdParameter.rpm.pid);
    expect(rpm.map((s) => s.value), [800, 820]);
    expect(rpm.every((s) => s.pid == 0x0C), isTrue);
  });

  test('delete cascades samples and events', () async {
    final trip = await trips.start(startAt(t0));
    await trips.appendSamples(trip.id, [sample(ObdParameter.rpm, 800, t0)]);
    await trips.addEvent(
      trip.id,
      TripEvent(at: t0, type: TripEventType.ac, value: 'on'),
    );
    await trips.delete(trip.id);
    expect(await count('trips'), 0);
    expect(await count('samples'), 0);
    expect(await count('events'), 0);
  });

  test('isShort below 60 s', () async {
    final a = await trips.start(startAt(t0));
    final shortTrip = await trips.finish(
      a.id,
      endedAt: t0.add(const Duration(seconds: 59)),
      reason: TripEndReason.engineOff,
    );
    final b = await trips.start(startAt(t0));
    final longTrip = await trips.finish(
      b.id,
      endedAt: t0.add(const Duration(seconds: 60)),
      reason: TripEndReason.engineOff,
    );
    expect(shortTrip.isShort, isTrue);
    expect(longTrip.isShort, isFalse);
  });

  test('location and notes are saved', () async {
    final trip = await trips.start(startAt(t0));
    await trips.setLocation(
      trip.id,
      const TripLocation(lat: 33.6844, lon: 73.0479, accuracyM: 900),
    );
    await trips.updateNotes(
      trip.id,
      tag: TripTag.afterRepair,
      note: 'new plugs',
    );
    final saved = await trips.trip(trip.id);
    expect(saved.location?.lat, 33.6844);
    expect(saved.location?.accuracyM, 900);
    expect(saved.tag, TripTag.afterRepair);
    expect(saved.note, 'new plugs');
    expect(await trips.storageBytes(), greaterThan(0));
  });

  test('setScan stores MIL and codes', () async {
    final trip = await trips.start(startAt(t0));
    await trips.setScan(
      trip.id,
      DtcScan(
        milOn: true,
        dtcCount: 1,
        stored: const ['P0133'],
        pending: const [],
        at: t0,
      ),
    );
    final saved = await trips.trip(trip.id);
    expect(saved.milOn, isTrue);
    expect(saved.dtcCount, 1);
    expect(saved.storedCodes, ['P0133']);
    expect(saved.pendingCodes, isEmpty);
    expect(saved.scanned, isTrue);
    expect(saved.scanAt, t0);
  });

  test('unscanned trip has null scan fields', () async {
    final trip = await trips.start(startAt(t0));
    final saved = await trips.trip(trip.id);
    expect(saved.milOn, isNull);
    expect(saved.storedCodes, isNull);
    expect(saved.pendingCodes, isNull);
    expect(saved.scanned, isFalse);
  });

  test('a scan with unreadable parts keeps them null', () async {
    final trip = await trips.start(startAt(t0));
    await trips.setScan(trip.id, DtcScan(milOn: false, dtcCount: 0, at: t0));
    final saved = await trips.trip(trip.id);
    expect(saved.milOn, isFalse);
    expect(saved.storedCodes, isNull);
    expect(saved.scanned, isTrue);
  });
}
