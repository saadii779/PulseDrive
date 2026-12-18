import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/trip.dart';
import '../../services/recording/trip_recorder.dart';
import '../../services/storage/trip_repository.dart';

/// The trip list. Reloads when a trip ends.
class TripsController extends ChangeNotifier {
  TripsController({required this.trips, required TripRecorder recorder}) {
    _sub = recorder.tripEnded.listen((_) => unawaited(reload()));
  }

  final TripRepository trips;
  late final StreamSubscription<TripEndReason> _sub;
  bool _disposed = false;

  List<Trip> list = [];
  int storageBytes = 0;
  bool loading = true;

  /// Null shows every car.
  String? _vehicleFilter;
  String? get vehicleFilter => _vehicleFilter;
  set vehicleFilter(String? id) {
    _vehicleFilter = id;
    unawaited(reload());
  }

  Future<void> reload() async {
    final loaded = await trips.list(vehicleId: _vehicleFilter);
    final bytes = await trips.storageBytes();
    if (_disposed) return;
    list = loaded;
    storageBytes = bytes;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_sub.cancel());
    super.dispose();
  }
}
