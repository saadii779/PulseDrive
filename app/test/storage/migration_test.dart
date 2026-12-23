import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/services/storage/pulse_database.dart';
import 'package:pulsedrive/services/storage/trip_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The Step 3 (version 1) schema, as phones in the field have it.
const v1Schema = [
  '''CREATE TABLE vehicles (
      id TEXT PRIMARY KEY, name TEXT NOT NULL, make TEXT NOT NULL,
      model TEXT NOT NULL, year INTEGER NOT NULL, transmission TEXT NOT NULL,
      engine_cc INTEGER, vin TEXT, adapter_address TEXT, adapter_name TEXT,
      created_at INTEGER NOT NULL)''',
  'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)',
  '''CREATE TABLE trips (
      id TEXT PRIMARY KEY,
      vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
      adapter_name TEXT, adapter_identity TEXT, protocol TEXT, ecu_source TEXT,
      supported_pids TEXT,
      started_at INTEGER NOT NULL, ended_at INTEGER, tz_offset_min INTEGER,
      end_reason TEXT,
      resting_voltage_v REAL, resting_voltage_at INTEGER,
      lat REAL, lon REAL, location_accuracy_m REAL,
      distance_km REAL, sample_count INTEGER NOT NULL DEFAULT 0,
      tag TEXT NOT NULL DEFAULT 'normal', note TEXT, app_version TEXT)''',
  '''CREATE TABLE samples (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      pid INTEGER NOT NULL, value REAL, quality TEXT NOT NULL,
      requested_at INTEGER NOT NULL, received_at INTEGER NOT NULL,
      latency_ms INTEGER NOT NULL, ecu_source TEXT)''',
  '''CREATE TABLE events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      at INTEGER NOT NULL, type TEXT NOT NULL, value TEXT)''',
];

void main() {
  test('migration from v1 keeps cars and trips and adds columns', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('pd_migration');
    final path = '${dir.path}/pulsedrive.db';
    final v1 = await databaseFactoryFfiNoIsolate.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          for (final sql in v1Schema) {
            await db.execute(sql);
          }
        },
      ),
    );
    await v1.insert('vehicles', {
      'id': 'car-1',
      'name': 'Civic',
      'make': 'Honda',
      'model': 'Civic',
      'year': 2021,
      'transmission': 'automatic',
      'created_at': 0,
    });
    await v1.insert('trips', {
      'id': 'trip-1',
      'vehicle_id': 'car-1',
      'started_at': 1000,
      'ended_at': 61000,
      'end_reason': 'engine_off',
    });
    await v1.close();

    final db = await PulseDatabase.open(
      path: path,
      factory: databaseFactoryFfiNoIsolate,
      singleInstance: false,
    );
    expect(await db.getVersion(), PulseDatabase.version);
    final trips = await TripRepository(db).list();
    expect(trips.single.id, 'trip-1');
    expect(trips.single.milOn, isNull);
    expect(trips.single.scanned, isFalse);
    final columns = [
      for (final row in await db.rawQuery('PRAGMA table_info(trips)'))
        row['name'],
    ];
    expect(
      columns,
      containsAll([
        'mil_on',
        'dtc_count',
        'stored_codes',
        'pending_codes',
        'scan_at',
      ]),
    );
    // Cars from before accounts wait for the first account to claim them.
    expect((await db.query('vehicles')).single['owner'], '');
    await db.close();
    await dir.delete(recursive: true);
  });
}
