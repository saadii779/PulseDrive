import 'package:geolocator/geolocator.dart';

import '../../models/trip.dart';

/// One coarse location per trip, so Step 6 can look up the weather for it.
/// No GPS track is recorded.
abstract interface class LocationProvider {
  Future<bool> hasPermission();

  /// Asks the user. Only called from the setup screen or when adding a car,
  /// never during an auto-started trip.
  Future<bool> requestPermission();

  /// A coarse fix, or null when permission is missing (never prompts),
  /// location is off, or no fix arrives within [timeLimit].
  Future<TripLocation?> coarse({
    Duration timeLimit = const Duration(seconds: 20),
  });
}

class GeolocatorLocationProvider implements LocationProvider {
  const GeolocatorLocationProvider();

  static bool _granted(LocationPermission p) =>
      p == LocationPermission.always || p == LocationPermission.whileInUse;

  @override
  Future<bool> hasPermission() async {
    try {
      return _granted(await Geolocator.checkPermission());
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return _granted(await Geolocator.requestPermission());
    } catch (_) {
      return false;
    }
  }

  @override
  Future<TripLocation?> coarse({
    Duration timeLimit = const Duration(seconds: 20),
  }) async {
    try {
      if (!await hasPermission()) return null;
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: timeLimit,
        ),
      );
      return TripLocation(
        lat: position.latitude,
        lon: position.longitude,
        accuracyM: position.accuracy,
      );
    } catch (_) {
      return null;
    }
  }
}
