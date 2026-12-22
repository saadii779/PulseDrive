import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/trip.dart';
import '../storage/trip_repository.dart';
import '../storage/vehicle_repository.dart';
import 'trip_csv.dart';

/// Writes trip CSVs to the app's temporary folder and opens the share sheet
/// (WhatsApp, Drive, email). Recordings never go into the code repository.
class TripExporter {
  TripExporter({
    required this.trips,
    required this.vehicles,
    Future<Directory> Function()? tempDir,
    Future<void> Function(List<String> paths)? share,
  }) : _tempDir = tempDir ?? _defaultDir,
       _share = share ?? _shareSheet;

  final TripRepository trips;
  final VehicleRepository vehicles;
  final Future<Directory> Function() _tempDir;
  final Future<void> Function(List<String> paths) _share;

  static Future<Directory> _defaultDir() async {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'exports'),
    );
    return dir.create(recursive: true);
  }

  static Future<void> _shareSheet(List<String> paths) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [for (final path in paths) XFile(path, mimeType: 'text/csv')],
        subject: 'PulseDrive trip recording',
      ),
    );
  }

  /// Returns the raw and 1-second file paths, in that order.
  Future<List<String>> writeFiles(String tripId) async {
    final trip = await trips.trip(tripId);
    final vehicle = await vehicles.byId(trip.vehicleId);
    if (vehicle == null) throw StateError('The trip has no car.');
    final data = TripExportData(
      trip: trip,
      vehicle: vehicle,
      samples: await trips.samples(tripId),
      events: await trips.events(tripId),
    );
    final dir = await _tempDir();
    final base = TripCsv.baseName(data);
    final raw = File(p.join(dir.path, '${base}_raw.csv'));
    final grid = File(p.join(dir.path, '${base}_1s.csv'));
    // Small files; synchronous writes keep the export a single step.
    raw.writeAsStringSync(TripCsv.raw(data), flush: true);
    grid.writeAsStringSync(TripCsv.grid(data), flush: true);
    return [raw.path, grid.path];
  }

  Future<void> shareTrip(String tripId) async =>
      _share(await writeFiles(tripId));

  /// Shares every finished trip of a car that is not short and not tagged test.
  /// Returns how many trips were shared.
  Future<int> shareAll(String vehicleId) async {
    final chosen = [
      for (final trip in await trips.list(vehicleId: vehicleId))
        if (!trip.isOpen && !trip.isShort && trip.tag != TripTag.test) trip,
    ];
    if (chosen.isEmpty) return 0;
    final paths = <String>[
      for (final trip in chosen.reversed) ...await writeFiles(trip.id),
    ];
    await _share(paths);
    return chosen.length;
  }
}
