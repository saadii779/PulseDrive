import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../models/health.dart';
import '../health/baseline.dart';
import '../health/checks.dart';
import '../health/drive_window.dart';
import '../health/fault_patterns.dart';
import '../health/health_engine.dart';
import '../health/weather.dart';

/// Why an alert is no longer open.
enum AlertClosed { backToNormal, repaired }

/// An alert as saved, with the evidence it was raised on.
class SavedAlert {
  const SavedAlert({
    required this.id,
    required this.family,
    required this.check,
    required this.pattern,
    required this.severity,
    required this.raisedAt,
    required this.perTrip,
    this.closedAt,
    this.closedWhy,
    this.snoozedUntil,
    this.notifiedAt,
  });

  final String id;
  final FaultFamily family;
  final Check check;
  final FaultPattern pattern;
  final Severity severity;
  final DateTime raisedAt;

  /// Difference from normal on each drive, oldest first.
  final List<double> perTrip;
  final DateTime? closedAt;
  final AlertClosed? closedWhy;
  final DateTime? snoozedUntil;
  final DateTime? notifiedAt;

  bool get open => closedAt == null;
  bool snoozed(DateTime now) => snoozedUntil?.isAfter(now) ?? false;

  Map<String, Object?> toRow(String vehicleId) => {
    'vehicle_id': vehicleId,
    'id': id,
    'family': family.name,
    'pattern': pattern.name,
    'severity': severity.name,
    'raised_at': raisedAt.millisecondsSinceEpoch,
    'closed_at': closedAt?.millisecondsSinceEpoch,
    'closed_why': closedWhy?.name,
    'snoozed_until': snoozedUntil?.millisecondsSinceEpoch,
    'notified_at': notifiedAt?.millisecondsSinceEpoch,
    'data': jsonEncode({'check': check.name, 'per_trip': perTrip}),
  };

  factory SavedAlert.fromRow(Map<String, Object?> row) {
    DateTime? time(String key) => row[key] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row[key]! as int, isUtc: true);
    final data = jsonDecode(row['data']! as String) as Map<String, dynamic>;
    return SavedAlert(
      id: row['id']! as String,
      family: FaultFamily.values.byName(row['family']! as String),
      check: Check.values.byName(data['check'] as String),
      pattern: FaultPattern.values.byName(row['pattern']! as String),
      severity: Severity.values.byName(row['severity']! as String),
      raisedAt: time('raised_at')!,
      closedAt: time('closed_at'),
      closedWhy: row['closed_why'] == null
          ? null
          : AlertClosed.values.byName(row['closed_why']! as String),
      snoozedUntil: time('snoozed_until'),
      notifiedAt: time('notified_at'),
      perTrip: [
        for (final v in data['per_trip'] as List) (v as num).toDouble(),
      ],
    );
  }
}

/// The owner's choices for one car.
class HealthPreferences {
  const HealthPreferences({
    this.settings = const HealthSettings(),
    this.muted = const {},
  });
  final HealthSettings settings;

  /// Families that never notify.
  final Set<FaultFamily> muted;

  String toJson() => jsonEncode({
    'sensitivity': [
      for (final (at, level) in settings.sensitivity)
        [at.millisecondsSinceEpoch, level.name],
    ],
    'relearn': {
      for (final MapEntry(:key, :value) in settings.relearn.entries)
        key.name: value.millisecondsSinceEpoch,
    },
    'muted': [for (final f in muted) f.name],
  });

  factory HealthPreferences.fromJson(String text) {
    final json = jsonDecode(text) as Map<String, dynamic>;
    DateTime at(Object? ms) =>
        DateTime.fromMillisecondsSinceEpoch(ms! as int, isUtc: true);
    return HealthPreferences(
      settings: HealthSettings(
        sensitivity: [
          for (final row in (json['sensitivity'] as List).cast<List<dynamic>>())
            (at(row[0]), Sensitivity.values.byName(row[1] as String)),
        ],
        relearn: {
          for (final MapEntry(:key, :value) in (json['relearn'] as Map).entries)
            FaultFamily.values.byName(key as String): at(value),
        },
      ),
      muted: {
        for (final f in json['muted'] as List)
          FaultFamily.values.byName(f as String),
      },
    );
  }
}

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

  /// The current model of each check, replacing what was saved before.
  Future<void> saveBaselines(String vehicleId, Iterable<Baseline> all) =>
      _db.transaction((tx) async {
        await tx.delete(
          'baselines',
          where: 'vehicle_id = ?',
          whereArgs: [vehicleId],
        );
        for (final b in all) {
          await tx.insert('baselines', {
            'vehicle_id': vehicleId,
            'check_name': b.check.name,
            'version': b.version,
            'learnt_at': b.learntAt.millisecondsSinceEpoch,
            'data': jsonEncode(b.toJson()),
          });
        }
      });

  /// Newest first.
  Future<List<SavedAlert>> alerts(String vehicleId) async => [
    for (final row in await _db.query(
      'alerts',
      where: 'vehicle_id = ?',
      whereArgs: [vehicleId],
      orderBy: 'raised_at DESC, id',
    ))
      SavedAlert.fromRow(row),
  ];

  Future<void> saveAlert(String vehicleId, SavedAlert alert) => _db.insert(
    'alerts',
    alert.toRow(vehicleId),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> deleteAlert(String vehicleId, String id) => _db.delete(
    'alerts',
    where: 'vehicle_id = ? AND id = ?',
    whereArgs: [vehicleId, id],
  );

  Future<void> snooze(String vehicleId, String id, DateTime? until) =>
      _db.update(
        'alerts',
        {'snoozed_until': until?.millisecondsSinceEpoch},
        where: 'vehicle_id = ? AND id = ?',
        whereArgs: [vehicleId, id],
      );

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

  Future<HealthPreferences> preferences(String vehicleId) async {
    final text = await _setting('health:$vehicleId');
    return text == null
        ? const HealthPreferences()
        : HealthPreferences.fromJson(text);
  }

  Future<void> savePreferences(String vehicleId, HealthPreferences value) =>
      _save('health:$vehicleId', value.toJson());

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
