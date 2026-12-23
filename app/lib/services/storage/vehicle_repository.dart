import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../models/obd.dart';
import '../../models/vehicle.dart';

/// A car with recorded trips cannot be deleted: its trips would lose their car.
class VehicleInUseException implements Exception {
  final int tripCount;
  const VehicleInUseException(this.tripCount);
  @override
  String toString() => 'Car has $tripCount trips.';
}

class VehicleRepository {
  VehicleRepository(this._db);

  final Database _db;

  /// The account whose cars are visible; '' in a build without accounts.
  String get owner => _owner;
  String _owner = '';
  String get _selectedKey =>
      _owner.isEmpty ? 'selected_vehicle' : 'selected_vehicle:$_owner';

  /// Cars added before there was an account go to the first one that logs in,
  /// so their trips are not lost.
  Future<void> setOwner(String owner) async {
    _owner = owner;
    if (owner.isEmpty) return;
    await _db.update('vehicles', {'owner': owner}, where: "owner = ''");
  }

  Future<List<Vehicle>> all() async => [
    for (final row in await _db.query(
      'vehicles',
      where: 'owner = ?',
      whereArgs: [_owner],
      orderBy: 'created_at, id',
    ))
      Vehicle.fromRow(row),
  ];

  Future<Vehicle?> byId(String id) => _one('id = ?', [id]);

  Future<Vehicle?> byVin(String vin) => _one('vin = ?', [vin]);

  Future<Vehicle?> _one(String where, List<Object?> args) async {
    final rows = await _db.query(
      'vehicles',
      where: '$where AND owner = ?',
      whereArgs: [...args, _owner],
      limit: 1,
    );
    return rows.isEmpty ? null : Vehicle.fromRow(rows.single);
  }

  Future<Vehicle> add(VehicleDraft draft) async {
    final vehicle = Vehicle(
      id: const Uuid().v4(),
      name: draft.name.trim(),
      make: draft.make.trim(),
      model: draft.model.trim(),
      year: draft.year,
      transmission: draft.transmission,
      engineCc: draft.engineCc,
      demo: draft.demo,
      createdAt: DateTime.now().toUtc(),
    );
    await _db.insert('vehicles', {...vehicle.toRow(), 'owner': _owner});
    return vehicle;
  }

  Future<void> update(Vehicle vehicle) => _db.update(
    'vehicles',
    vehicle.toRow(),
    where: 'id = ?',
    whereArgs: [vehicle.id],
  );

  /// A demo car takes its pretend drives with it.
  Future<void> delete(String id) async {
    if ((await byId(id))?.demo ?? false) {
      await _db.delete('trips', where: 'vehicle_id = ?', whereArgs: [id]);
    }
    final count =
        Sqflite.firstIntValue(
          await _db.rawQuery(
            'SELECT count(*) FROM trips WHERE vehicle_id = ?',
            [id],
          ),
        ) ??
        0;
    if (count > 0) throw VehicleInUseException(count);
    await _db.transaction((tx) async {
      await tx.delete('vehicles', where: 'id = ?', whereArgs: [id]);
      await tx.delete('settings', where: 'key = ?', whereArgs: ['health:$id']);
      await tx.delete(
        'settings',
        where: 'key = ? AND value = ?',
        whereArgs: [_selectedKey, id],
      );
    });
  }

  Future<void> rememberAdapter(String id, ObdDevice device) => _db.update(
    'vehicles',
    {'adapter_address': device.address, 'adapter_name': device.name},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> setVin(String id, String vin) =>
      _db.update('vehicles', {'vin': vin}, where: 'id = ?', whereArgs: [id]);

  Future<String?> selectedId() async {
    final rows = await _db.query(
      'settings',
      where: 'key = ?',
      whereArgs: [_selectedKey],
    );
    return rows.isEmpty ? null : rows.single['value'] as String?;
  }

  Future<void> select(String? id) async {
    if (id == null) {
      await _db.delete('settings', where: 'key = ?', whereArgs: [_selectedKey]);
    } else {
      await _db.insert('settings', {
        'key': _selectedKey,
        'value': id,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }
}
