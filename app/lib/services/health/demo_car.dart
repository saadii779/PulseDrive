import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../models/vehicle.dart';
import '../obd/simulated_car.dart';
import '../storage/trip_repository.dart';
import 'demo_drives.dart';

/// A pretend car that shows how learning goes, without an adapter or a week of
/// driving. Its drives go through the same storage and the same learning as real
/// ones, are marked as tests, and count only for this car.
const demoCarDraft = VehicleDraft(
  name: 'Demo car',
  make: 'Demo',
  model: 'Civic',
  year: 2021,
  transmission: Transmission.automatic,
  demo: true,
);

/// Drives the demo car can have. Its first day is this many half days ago, so
/// none of them lies in the future.
const demoDriveLimit = 40;

/// Saves the next [count] drives of the demo car.
Future<void> addDemoDrives(
  TripRepository trips,
  String vehicleId, {
  required int count,
  DateTime? now,
}) async {
  final existing = await trips.list(vehicleId: vehicleId);
  final today = now ?? DateTime.now().toUtc();
  // The day is kept from the first drive, so that later ones follow it.
  final first = existing.isEmpty
      ? DateTime.utc(today.year, today.month, today.day - demoDriveLimit ~/ 2)
      : existing.last.startedAt.copyWith(
          hour: 0,
          minute: 0,
          second: 0,
          millisecond: 0,
          microsecond: 0,
        );
  final from = existing.length;
  for (var i = from; i < from + count && i < demoDriveLimit; i++) {
    final drive = demoCarDrive(i, first: first);
    final trip = await trips.start(
      TripStart(
        vehicleId: vehicleId,
        adapterName: SimulatedCar.device.name,
        supportedPids: [
          for (final p in ObdParameter.values)
            if (!p.isAdapterCommand) p.pid,
        ],
        startedAt: drive.startedAt,
        tzOffsetMin: 300,
        restingVoltageV: drive.restingVoltage,
        restingVoltageAt: drive.startedAt.subtract(const Duration(seconds: 20)),
        appVersion: 'demo',
      ),
    );
    // First, so that a stopped app cannot leave a pretend drive unmarked.
    await trips.updateNotes(trip.id, tag: TripTag.test, note: 'Demo drive');
    await trips.setScan(
      trip.id,
      DtcScan(
        milOn: false,
        dtcCount: 0,
        stored: const [],
        pending: const [],
        at: drive.startedAt,
      ),
    );
    await trips.appendSamples(trip.id, drive.samples);
    for (final event in drive.events) {
      await trips.addEvent(trip.id, event);
    }
    await trips.finish(
      trip.id,
      endedAt: drive.endedAt,
      reason: TripEndReason.engineOff,
    );
  }
}
