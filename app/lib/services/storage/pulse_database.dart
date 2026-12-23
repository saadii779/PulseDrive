// Adapted, with credit, from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/repositories/obd_recording_repository.dart. PulseDrive keeps the sessions/samples
// layout (one row per reading, with request and receipt times) and adds cars, trip
// context (resting voltage, location, end reason, tag) and timestamped events
// (AC changes and connection gaps).
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class PulseDatabase {
  /// 1: Step 3. 2: Step 4 adds the engine-light and trouble-code scan to trips.
  /// 3: cars belong to an account, so two people can share a phone.
  /// 4: what the fault checks keep: cached windows, outside temperature, learnt
  /// baselines and alerts; and which car is a pretend one.
  static const version = 4;

  /// Opens (and on first run creates) the PulseDrive database.
  /// Tests pass an in-memory path and the FFI factory.
  /// [singleInstance] false gives every caller its own connection; tests use it
  /// so each in-memory database starts empty.
  static Future<Database> open({
    String? path,
    DatabaseFactory? factory,
    bool singleInstance = true,
  }) async {
    final dbFactory = factory ?? databaseFactory;
    final dbPath =
        path ?? p.join(await dbFactory.getDatabasesPath(), 'pulsedrive.db');
    return dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        singleInstance: singleInstance,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) => _create(db),
        onUpgrade: (db, from, to) async {
          if (from < 2) await _addScanColumns(db);
          if (from < 3) {
            await db.execute(
              "ALTER TABLE vehicles ADD COLUMN owner TEXT NOT NULL DEFAULT ''",
            );
          }
          if (from < 4) {
            await db.execute(
              'ALTER TABLE vehicles ADD COLUMN demo INTEGER NOT NULL DEFAULT 0',
            );
            await _createHealth(db);
          }
        },
      ),
    );
  }

  static Future<void> _create(Database db) async {
    await db.execute('''CREATE TABLE vehicles (
      id TEXT PRIMARY KEY, name TEXT NOT NULL, make TEXT NOT NULL,
      model TEXT NOT NULL, year INTEGER NOT NULL, transmission TEXT NOT NULL,
      engine_cc INTEGER, vin TEXT, adapter_address TEXT, adapter_name TEXT,
      created_at INTEGER NOT NULL, owner TEXT NOT NULL DEFAULT '',
      demo INTEGER NOT NULL DEFAULT 0)''');
    await db.execute(
      'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)',
    );
    await db.execute('''CREATE TABLE trips (
      id TEXT PRIMARY KEY,
      vehicle_id TEXT NOT NULL REFERENCES vehicles(id),
      adapter_name TEXT, adapter_identity TEXT, protocol TEXT, ecu_source TEXT,
      supported_pids TEXT,
      started_at INTEGER NOT NULL, ended_at INTEGER, tz_offset_min INTEGER,
      end_reason TEXT,
      resting_voltage_v REAL, resting_voltage_at INTEGER,
      lat REAL, lon REAL, location_accuracy_m REAL,
      distance_km REAL, sample_count INTEGER NOT NULL DEFAULT 0,
      tag TEXT NOT NULL DEFAULT 'normal', note TEXT, app_version TEXT,
      mil_on INTEGER, dtc_count INTEGER, stored_codes TEXT, pending_codes TEXT,
      scan_at INTEGER)''');
    await db.execute('''CREATE TABLE samples (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      pid INTEGER NOT NULL, value REAL, quality TEXT NOT NULL,
      requested_at INTEGER NOT NULL, received_at INTEGER NOT NULL,
      latency_ms INTEGER NOT NULL, ecu_source TEXT)''');
    await db.execute('''CREATE TABLE events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      at INTEGER NOT NULL, type TEXT NOT NULL, value TEXT)''');
    await db.execute(
      'CREATE INDEX samples_trip_time ON samples(trip_id, received_at)',
    );
    await db.execute('CREATE INDEX events_trip_time ON events(trip_id, at)');
    await _createHealth(db);
  }

  static Future<void> _createHealth(Database db) async {
    // Both can be worked out again from the readings or fetched again.
    await db.execute('''CREATE TABLE trip_windows (
      trip_id TEXT PRIMARY KEY REFERENCES trips(id) ON DELETE CASCADE,
      version INTEGER NOT NULL, data TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE trip_weather (
      trip_id TEXT PRIMARY KEY REFERENCES trips(id) ON DELETE CASCADE,
      data TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE baselines (
      vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
      check_name TEXT NOT NULL, version INTEGER NOT NULL,
      learnt_at INTEGER NOT NULL, data TEXT NOT NULL,
      PRIMARY KEY (vehicle_id, check_name))''');
    await db.execute('''CREATE TABLE alerts (
      vehicle_id TEXT NOT NULL REFERENCES vehicles(id) ON DELETE CASCADE,
      id TEXT NOT NULL, family TEXT NOT NULL, pattern TEXT NOT NULL,
      severity TEXT NOT NULL, raised_at INTEGER NOT NULL,
      closed_at INTEGER, closed_why TEXT,
      snoozed_until INTEGER, notified_at INTEGER, data TEXT NOT NULL,
      PRIMARY KEY (vehicle_id, id))''');
  }

  static Future<void> _addScanColumns(Database db) async {
    for (final column in [
      'mil_on INTEGER',
      'dtc_count INTEGER',
      'stored_codes TEXT',
      'pending_codes TEXT',
      'scan_at INTEGER',
    ]) {
      await db.execute('ALTER TABLE trips ADD COLUMN $column');
    }
  }
}
