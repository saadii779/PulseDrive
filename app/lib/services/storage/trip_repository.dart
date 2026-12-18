// Adapted with permission from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/repositories/obd_recording_repository.dart. Kept: one row per reading, batched
// writes in a transaction, and closing unfinished recordings at their last saved
// reading on start-up. Changed: trips belong to a car, carry PulseDrive's context
// (resting voltage, location, end reason, tag) and have timestamped events.
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../models/obd.dart';
import '../../models/trip.dart';

const _speedPid = 0x0D;

/// Distance from speed readings (km/h) by the trapezoid rule.
/// Intervals longer than 5 s are gaps and are not guessed across.
double distanceKm(List<StoredSample> speed) {
  final valid = speed.where((s) => s.pid == _speedPid && s.isValid).toList()
    ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
  var km = 0.0;
  for (var i = 1; i < valid.length; i++) {
    final ms = valid[i].receivedAt
        .difference(valid[i - 1].receivedAt)
        .inMilliseconds;
    if (ms <= 0 || ms > 5000) continue;
    final kmh = (valid[i].value! + valid[i - 1].value!) / 2;
    km += kmh * ms / 3600000;
  }
  return km;
}

int _ms(DateTime time) => time.millisecondsSinceEpoch;

StoredSample _sample(Map<String, Object?> row) => StoredSample(
  pid: row['pid']! as int,
  value: (row['value'] as num?)?.toDouble(),
  quality: ObdSampleStatus.values.byName(row['quality']! as String),
  requestedAt: DateTime.fromMillisecondsSinceEpoch(
    row['requested_at']! as int,
    isUtc: true,
  ),
  receivedAt: DateTime.fromMillisecondsSinceEpoch(
    row['received_at']! as int,
    isUtc: true,
  ),
  latencyMs: row['latency_ms']! as int,
  ecuSource: row['ecu_source'] as String?,
);

class TripRepository {
  TripRepository(this._db);

  final Database _db;

  static const _withAcCount =
      "SELECT trips.*, (SELECT count(*) FROM events WHERE events.trip_id = trips.id "
      "AND events.type = 'ac') AS ac_events FROM trips";

  Future<Trip> start(TripStart start) async {
    final id = const Uuid().v4();
    await _db.insert('trips', {
      'id': id,
      'vehicle_id': start.vehicleId,
      'adapter_name': start.adapterName,
      'adapter_identity': start.adapterIdentity,
      'protocol': start.protocol,
      'ecu_source': start.ecuSource,
      'supported_pids': start.supportedPids.join(','),
      'started_at': _ms(start.startedAt),
      'tz_offset_min': start.tzOffsetMin,
      'resting_voltage_v': start.restingVoltageV,
      'resting_voltage_at': start.restingVoltageAt == null
          ? null
          : _ms(start.restingVoltageAt!),
      'app_version': start.appVersion,
    });
    return trip(id);
  }

  /// One transaction per batch, so a crash loses at most the batch in memory.
  Future<void> appendSamples(String tripId, List<ObdSample> samples) async {
    if (samples.isEmpty) return;
    await _db.transaction((tx) async {
      final batch = tx.batch();
      for (final s in samples) {
        batch.insert('samples', {
          'trip_id': tripId,
          'pid': s.parameter.pid,
          'value': s.value,
          'quality': s.status.name,
          'requested_at': _ms(s.requestedAt),
          'received_at': _ms(s.receivedAt),
          'latency_ms': s.latencyMs,
          'ecu_source': s.source,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> addEvent(String tripId, TripEvent event) =>
      _db.insert('events', {
        'trip_id': tripId,
        'at': _ms(event.at),
        'type': event.type.db,
        'value': event.value,
      });

  Future<void> setLocation(String tripId, TripLocation location) => _db.update(
    'trips',
    {
      'lat': location.lat,
      'lon': location.lon,
      'location_accuracy_m': location.accuracyM,
    },
    where: 'id = ?',
    whereArgs: [tripId],
  );

  /// Saves the engine-light check made at the start of the trip.
  Future<void> setScan(String tripId, DtcScan scan) => _db.update(
    'trips',
    {
      'mil_on': scan.milOn == null ? null : (scan.milOn! ? 1 : 0),
      'dtc_count': scan.dtcCount,
      'stored_codes': scan.stored?.join(','),
      'pending_codes': scan.pending?.join(','),
      'scan_at': _ms(scan.at),
    },
    where: 'id = ?',
    whereArgs: [tripId],
  );

  Future<Trip> finish(
    String tripId, {
    required DateTime endedAt,
    required TripEndReason reason,
  }) async {
    await _close(_db, tripId, endedAt, reason);
    return trip(tripId);
  }

  Future<void> _close(
    DatabaseExecutor db,
    String tripId,
    DateTime endedAt,
    TripEndReason reason,
  ) async {
    final count =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT count(*) FROM samples WHERE trip_id = ?', [
            tripId,
          ]),
        ) ??
        0;
    final speed = await db.query(
      'samples',
      where: 'trip_id = ? AND pid = ?',
      whereArgs: [tripId, _speedPid],
      orderBy: 'received_at',
    );
    await db.update(
      'trips',
      {
        'ended_at': _ms(endedAt),
        'end_reason': reason.db,
        'sample_count': count,
        'distance_km': distanceKm(speed.map(_sample).toList()),
      },
      where: 'id = ?',
      whereArgs: [tripId],
    );
  }

  /// A killed app cannot finish its trip. Close each one at its last saved reading.
  Future<int> recoverInterrupted() async {
    final open = await _db.query(
      'trips',
      columns: ['id', 'started_at'],
      where: 'ended_at IS NULL',
    );
    for (final row in open) {
      final id = row['id']! as String;
      final last = Sqflite.firstIntValue(
        await _db.rawQuery(
          'SELECT max(received_at) FROM samples WHERE trip_id = ?',
          [id],
        ),
      );
      final endedAt = DateTime.fromMillisecondsSinceEpoch(
        last ?? row['started_at']! as int,
        isUtc: true,
      );
      await _close(_db, id, endedAt, TripEndReason.interrupted);
    }
    return open.length;
  }

  Future<List<Trip>> list({String? vehicleId}) async {
    final rows = await _db.rawQuery(
      '$_withAcCount ${vehicleId == null ? '' : 'WHERE vehicle_id = ? '}'
      'ORDER BY started_at DESC, rowid DESC',
      [?vehicleId],
    );
    return rows.map(Trip.fromRow).toList();
  }

  Future<Trip> trip(String id) async {
    final rows = await _db.rawQuery('$_withAcCount WHERE id = ?', [id]);
    if (rows.isEmpty) throw StateError('Trip $id not found.');
    return Trip.fromRow(rows.single);
  }

  Future<List<StoredSample>> samples(String tripId) async => [
    for (final row in await _db.query(
      'samples',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'received_at, id',
    ))
      _sample(row),
  ];

  /// One signal's readings in time order (uses the trip/time index).
  Future<List<StoredSample>> samplesOf(String tripId, int pid) async => [
    for (final row in await _db.query(
      'samples',
      where: 'trip_id = ? AND pid = ?',
      whereArgs: [tripId, pid],
      orderBy: 'received_at, id',
    ))
      _sample(row),
  ];

  Future<List<TripEvent>> events(String tripId) async => [
    for (final row in await _db.query(
      'events',
      where: 'trip_id = ?',
      whereArgs: [tripId],
      orderBy: 'at, id',
    ))
      TripEvent(
        at: DateTime.fromMillisecondsSinceEpoch(row['at']! as int, isUtc: true),
        type: TripEventType.fromDb(row['type']! as String),
        value: row['value'] as String?,
      ),
  ];

  Future<Map<int, int>> sampleCounts(String tripId) async => {
    for (final row in await _db.rawQuery(
      'SELECT pid, count(*) AS n FROM samples WHERE trip_id = ? GROUP BY pid',
      [tripId],
    ))
      row['pid']! as int: row['n']! as int,
  };

  Future<void> updateNotes(
    String tripId, {
    required TripTag tag,
    String? note,
  }) => _db.update(
    'trips',
    {
      'tag': tag.db,
      'note': (note?.trim().isEmpty ?? true) ? null : note!.trim(),
    },
    where: 'id = ?',
    whereArgs: [tripId],
  );

  Future<void> delete(String tripId) =>
      _db.delete('trips', where: 'id = ?', whereArgs: [tripId]);

  Future<int> storageBytes() async {
    final pages = Sqflite.firstIntValue(
      await _db.rawQuery('PRAGMA page_count'),
    );
    final size = Sqflite.firstIntValue(await _db.rawQuery('PRAGMA page_size'));
    return (pages ?? 0) * (size ?? 0);
  }
}
