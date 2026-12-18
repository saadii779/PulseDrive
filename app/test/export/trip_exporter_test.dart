import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/export/trip_exporter.dart';
import 'package:pulsedrive/services/storage/trip_repository.dart';
import 'package:pulsedrive/services/storage/vehicle_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/test_db.dart';

final t0 = DateTime.utc(2026, 12, 10, 8);

void main() {
  late Database db;
  late TripRepository trips;
  late VehicleRepository cars;
  late Vehicle civic;
  late Directory dir;
  late List<List<String>> shared;
  late TripExporter exporter;

  setUp(() async {
    db = await openTestDb();
    trips = TripRepository(db);
    cars = VehicleRepository(db);
    civic = await cars.add(
      const VehicleDraft(
        name: 'Civic',
        make: 'Honda',
        model: 'Civic',
        year: 2021,
        transmission: Transmission.automatic,
      ),
    );
    dir = await Directory.systemTemp.createTemp('pulsedrive_export');
    shared = [];
    exporter = TripExporter(
      trips: trips,
      vehicles: cars,
      tempDir: () async => dir,
      share: (paths) async => shared.add(paths),
    );
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<Trip> recorded(
    Duration length, {
    TripTag tag = TripTag.normal,
    bool finish = true,
    int minute = 0,
  }) async {
    final start = t0.add(Duration(minutes: minute));
    final trip = await trips.start(
      TripStart(
        vehicleId: civic.id,
        adapterName: 'OBDII',
        supportedPids: const [0x0C],
        startedAt: start,
        tzOffsetMin: 300,
        appVersion: '0.3.0',
      ),
    );
    await trips.appendSamples(trip.id, [
      ObdSample(
        parameter: ObdParameter.rpm,
        value: 800,
        status: ObdSampleStatus.valid,
        requestedAt: start,
        receivedAt: start.add(const Duration(milliseconds: 40)),
        latencyMs: 40,
        source: '7E8',
      ),
    ]);
    if (tag != TripTag.normal) await trips.updateNotes(trip.id, tag: tag);
    if (!finish) return trip;
    return trips.finish(
      trip.id,
      endedAt: start.add(length),
      reason: TripEndReason.engineOff,
    );
  }

  test('writeFiles writes two files into the temp dir', () async {
    final trip = await recorded(const Duration(minutes: 5));
    final paths = await exporter.writeFiles(trip.id);
    expect(paths, hasLength(2));
    expect(paths[0], endsWith('Civic_2026-12-10_1300_raw.csv'));
    expect(paths[1], endsWith('Civic_2026-12-10_1300_1s.csv'));
    for (final path in paths) {
      expect(path, startsWith(dir.path));
      expect(await File(path).length(), greaterThan(0));
    }
    expect(await File(paths[0]).readAsString(), startsWith('# car: Civic'));
  });

  test('shareTrip shares both files', () async {
    final trip = await recorded(const Duration(minutes: 5));
    await exporter.shareTrip(trip.id);
    expect(shared.single, hasLength(2));
  });

  test('shareAll skips short and test trips', () async {
    await recorded(const Duration(minutes: 5));
    await recorded(const Duration(seconds: 30), minute: 10);
    await recorded(const Duration(minutes: 5), tag: TripTag.test, minute: 20);
    await recorded(const Duration(minutes: 5), finish: false, minute: 30);
    await recorded(const Duration(minutes: 7), minute: 40);
    expect(await exporter.shareAll(civic.id), 2);
    expect(shared.single, hasLength(4));
  });

  test(
    'shareAll with nothing to share does not open the share sheet',
    () async {
      await recorded(const Duration(seconds: 10));
      expect(await exporter.shareAll(civic.id), 0);
      expect(shared, isEmpty);
    },
  );
}
