import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../models/health.dart';
import '../health/drive_window.dart';
import '../health/learning.dart';
import '../health/weather.dart';

class HealthRepository {
  HealthRepository(this._db);
  final Database _db;

  /// Raise when buildWindows changes, so that saved windows are built again.
  static const windowsVersion = 1;

  Future<List<DriveWindow>?> windows(String tripId) async {
    final rows = await _db.query(
      'trip_windows',
      where: 'trip_id = ? AND version = ?',
      whereArgs: [tripId, windowsVersion],
    );
    if (rows.isEmpty) return null;
    final list = jsonDecode(rows.single['data']! as String) as List;
    return [
      for (final w in list) DriveWindow.fromJson((w as List).cast<Object?>()),
    ];
  }

  Future<void> saveWindows(String tripId, List<DriveWindow> windows) =>
      _db.insert('trip_windows', {
        'trip_id': tripId,
        'version': windowsVersion,
        'data': jsonEncode([for (final w in windows) w.toJson()]),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<HourlyTemperature?> weather(String tripId) async {
    final rows = await _db.query(
      'trip_weather',
      where: 'trip_id = ?',
      whereArgs: [tripId],
    );
    return rows.isEmpty
        ? null
        : HourlyTemperature.fromJson(rows.single['data']! as String);
  }

  Future<void> saveWeather(String tripId, HourlyTemperature weather) =>
      _db.insert('trip_weather', {
        'trip_id': tripId,
        'data': weather.toJson(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// What was learnt for each check, replacing what was saved before.
  Future<void> saveBaselines(String vehicleId, Iterable<CheckLearning> all) =>
      _db.transaction((tx) async {
        await tx.delete(
          'baselines',
          where: 'vehicle_id = ?',
          whereArgs: [vehicleId],
        );
        for (final c in all.where((c) => c.learnt)) {
          await tx.insert('baselines', {
            'vehicle_id': vehicleId,
            'check_name': c.check.name,
            'version': c.baseline?.version ?? 1,
            'data': jsonEncode(c.toJson()),
          });
        }
      });

  Future<String?> _setting(String key) async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.single['value'] as String?;
  }

  Future<void> _save(String key, String value) => _db.insert('settings', {
    'key': key,
    'value': value,
  }, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Families to learn again from a time on, after a repair (E4-US6).
  Future<Map<FaultFamily, DateTime>> relearn(String vehicleId) async {
    final text = await _setting('health:$vehicleId');
    if (text == null) return const {};
    return {
      for (final MapEntry(:key, :value) in (jsonDecode(text) as Map).entries)
        FaultFamily.values.byName(key as String):
            DateTime.fromMillisecondsSinceEpoch(value as int, isUtc: true),
    };
  }

  Future<void> saveRelearn(String vehicleId, Map<FaultFamily, DateTime> all) =>
      _save(
        'health:$vehicleId',
        jsonEncode({
          for (final MapEntry(:key, :value) in all.entries)
            key.name: value.millisecondsSinceEpoch,
        }),
      );

  /// Null until the owner has answered.
  Future<bool?> weatherAllowed(String owner) async =>
      switch (await _setting('weather:$owner')) {
        'yes' => true,
        'no' => false,
        _ => null,
      };

  Future<void> allowWeather(String owner, bool allowed) =>
      _save('weather:$owner', allowed ? 'yes' : 'no');
}
