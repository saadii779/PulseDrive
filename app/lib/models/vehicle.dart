/// Manual or automatic matters for the idle module (E15): an automatic idles
/// differently in Drive than in Neutral.
enum Transmission { manual, automatic }

class Vehicle {
  final String id;
  final String name;
  final String make;
  final String model;
  final int year;
  final Transmission transmission;
  final int? engineCc;
  final String? vin;
  final String? adapterAddress;
  final String? adapterName;
  final DateTime createdAt;

  /// A pretend car with generated drives, for showing how learning works.
  final bool demo;

  const Vehicle({
    required this.id,
    required this.name,
    required this.make,
    required this.model,
    required this.year,
    required this.transmission,
    required this.createdAt,
    this.engineCc,
    this.vin,
    this.adapterAddress,
    this.adapterName,
    this.demo = false,
  });

  Vehicle copyWith({
    String? name,
    String? make,
    String? model,
    int? year,
    Transmission? transmission,
    int? Function()? engineCc,
    String? Function()? vin,
    String? Function()? adapterAddress,
    String? Function()? adapterName,
  }) => Vehicle(
    id: id,
    name: name ?? this.name,
    make: make ?? this.make,
    model: model ?? this.model,
    year: year ?? this.year,
    transmission: transmission ?? this.transmission,
    createdAt: createdAt,
    engineCc: engineCc != null ? engineCc() : this.engineCc,
    vin: vin != null ? vin() : this.vin,
    adapterAddress: adapterAddress != null
        ? adapterAddress()
        : this.adapterAddress,
    adapterName: adapterName != null ? adapterName() : this.adapterName,
    demo: demo,
  );

  Map<String, Object?> toRow() => {
    'id': id,
    'name': name,
    'make': make,
    'model': model,
    'year': year,
    'transmission': transmission.name,
    'engine_cc': engineCc,
    'vin': vin,
    'adapter_address': adapterAddress,
    'adapter_name': adapterName,
    'created_at': createdAt.millisecondsSinceEpoch,
    'demo': demo ? 1 : 0,
  };

  factory Vehicle.fromRow(Map<String, Object?> row) => Vehicle(
    id: row['id']! as String,
    name: row['name']! as String,
    make: row['make']! as String,
    model: row['model']! as String,
    year: row['year']! as int,
    transmission: Transmission.values.byName(row['transmission']! as String),
    engineCc: row['engine_cc'] as int?,
    vin: row['vin'] as String?,
    adapterAddress: row['adapter_address'] as String?,
    adapterName: row['adapter_name'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      row['created_at']! as int,
      isUtc: true,
    ),
    demo: row['demo'] == 1,
  );
}

/// What the user types in when adding a car.
class VehicleDraft {
  final String name;
  final String make;
  final String model;
  final int year;
  final Transmission transmission;
  final int? engineCc;
  final bool demo;

  const VehicleDraft({
    required this.name,
    required this.make,
    required this.model,
    required this.year,
    required this.transmission,
    this.engineCc,
    this.demo = false,
  });
}
