import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/storage/vehicle_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/test_db.dart';

const civic = VehicleDraft(
  name: 'Civic',
  make: 'Honda',
  model: 'Civic',
  year: 2021,
  transmission: Transmission.automatic,
  engineCc: 1500,
);

const alto = VehicleDraft(
  name: 'Alto',
  make: 'Suzuki',
  model: 'Alto VXR',
  year: 2021,
  transmission: Transmission.manual,
);

void main() {
  late Database db;
  late VehicleRepository cars;

  setUp(() async {
    db = await openTestDb();
    cars = VehicleRepository(db);
  });

  tearDown(() => db.close());

  Future<void> insertTrip(String vehicleId) => db.insert('trips', {
    'id': 'trip-1',
    'vehicle_id': vehicleId,
    'adapter_name': 'OBDII',
    'started_at': 1,
  });

  test('add then all returns the car with its fields', () async {
    final added = await cars.add(civic);
    final all = await cars.all();
    expect(all, hasLength(1));
    final car = all.single;
    expect(car.id, added.id);
    expect(car.name, 'Civic');
    expect(car.make, 'Honda');
    expect(car.year, 2021);
    expect(car.transmission, Transmission.automatic);
    expect(car.engineCc, 1500);
    expect(car.vin, isNull);
  });

  test('select persists and selectedId reads it back', () async {
    final car = await cars.add(civic);
    expect(await cars.selectedId(), isNull);
    await cars.select(car.id);
    expect(await cars.selectedId(), car.id);
    await cars.select(null);
    expect(await cars.selectedId(), isNull);
  });

  test('byVin finds the car after setVin', () async {
    final car = await cars.add(civic);
    await cars.add(alto);
    expect(await cars.byVin('MAT39100000000000'), isNull);
    await cars.setVin(car.id, 'MAT39100000000000');
    final found = await cars.byVin('MAT39100000000000');
    expect(found?.id, car.id);
    expect(found?.vin, 'MAT39100000000000');
  });

  test('rememberAdapter stores address and name', () async {
    final car = await cars.add(civic);
    await cars.rememberAdapter(
      car.id,
      const ObdDevice(name: 'OBDII', address: '00:1D:A5:68:98:8B'),
    );
    final saved = await cars.byId(car.id);
    expect(saved?.adapterAddress, '00:1D:A5:68:98:8B');
    expect(saved?.adapterName, 'OBDII');
  });

  test(
    'delete with trips throws VehicleInUseException(tripCount: 1)',
    () async {
      final car = await cars.add(civic);
      await insertTrip(car.id);
      await expectLater(
        cars.delete(car.id),
        throwsA(
          isA<VehicleInUseException>().having((e) => e.tripCount, 'trips', 1),
        ),
      );
      expect(await cars.all(), hasLength(1));
    },
  );

  test(
    'delete without trips removes it and clears selection if it was selected',
    () async {
      final car = await cars.add(civic);
      final other = await cars.add(alto);
      await cars.select(car.id);
      await cars.delete(car.id);
      expect((await cars.all()).map((c) => c.id), [other.id]);
      expect(await cars.selectedId(), isNull);
    },
  );
}
