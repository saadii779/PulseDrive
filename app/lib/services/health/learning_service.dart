import 'dart:async';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../../models/health.dart';
import '../../models/trip.dart';
import '../session/drive_session.dart';
import '../storage/health_repository.dart';
import '../storage/trip_repository.dart';
import 'drive_window.dart';
import 'learning.dart';
import 'weather.dart';

/// Keeps what is known about the selected car's normal up to date: after each
/// drive, when the car changes, and when a trip is tagged or deleted.
class LearningService extends ChangeNotifier {
  LearningService({
    required this.session,
    required this.trips,
    required this.store,
    this.weather = const OpenMeteo(),
    this.background = true,
  }) {
    session.addListener(_onSession);
    _ended = session.recorder.tripEnded.listen((_) => refresh());
    _onSession();
  }

  final DriveSession session;
  final TripRepository trips;
  final HealthRepository store;
  final WeatherSource weather;

  /// Work off the screen's thread. Tests turn it off.
  final bool background;

  late final StreamSubscription<TripEndReason> _ended;
  bool _disposed = false;
  String? _key;
  Future<void> _chain = Future.value();
  bool _queued = false;

  /// Trips already loaded, so a new drive does not read all the others again.
  final _windows = <String, List<DriveWindow>>{};

  /// Null until the selected car has been looked at.
  CarLearning? get learning => _learning;
  CarLearning? _learning;

  /// Finished drives of the car, by id, for naming the ones left out.
  Map<String, Trip> get drives => _drives;
  Map<String, Trip> _drives = const {};

  Map<FaultFamily, DateTime> get relearn => _relearn;
  Map<FaultFamily, DateTime> _relearn = const {};

  /// Working the baseline out failed; the drives themselves are safe.
  bool get failed => _failed;
  bool _failed = false;

  /// Whether the owner lets the app ask for the outside temperature online;
  /// null until they have answered.
  bool? get weatherAllowed => _weatherAllowed;
  bool? _weatherAllowed;

  /// Drives without an outside temperature that could get one online.
  int get weatherWaiting => _weatherWaiting;
  int _weatherWaiting = 0;

  /// Drives that can never get one: the car does not report it and no place was
  /// saved.
  int get weatherLost => _weatherLost;
  int _weatherLost = 0;

  void _onSession() {
    final key = '${session.cars.owner}/${session.selected?.id}';
    if (key == _key) return;
    _key = key;
    _windows.clear();
    _learning = null;
    _drives = const {};
    _changed();
    unawaited(refresh());
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Runs once more after the run in progress, however often it is asked.
  Future<void> refresh() {
    if (_queued) return _chain;
    _queued = true;
    return _chain = _chain.then((_) async {
      _queued = false;
      if (_disposed) return;
      try {
        await _run();
      } catch (_) {
        _failed = true;
        _changed();
      }
    });
  }

  Future<T> _work<T>(T Function() task) =>
      background ? Isolate.run(task) : Future.sync(task);

  Future<void> _run() async {
    final car = session.selected;
    final key = _key;
    if (car == null) return;
    bool stale() => _disposed || key != _key;

    final allowed = await store.weatherAllowed(session.cars.owner);
    final relearn = await store.relearn(car.id);
    final all = [
      for (final t in await trips.list(vehicleId: car.id))
        if (!t.isOpen) t,
    ];
    var waiting = 0, lost = 0;
    _online = true;
    final drives = <DriveData>[];
    for (final trip in all) {
      if (stale()) return;
      var windows = _windows[trip.id] ??= await _windowsOf(trip.id);
      if (windows.any((w) => w.running && w.ambient == null)) {
        final hourly = await _weatherOf(trip, allowed ?? false);
        if (hourly != null) {
          windows = _windows[trip.id] = [
            for (final w in windows)
              w.ambient != null ? w : w.withAmbient(hourly.at(w.start)),
          ];
        } else if (trip.location == null) {
          lost++;
        } else {
          waiting++;
        }
      }
      drives.add(DriveData(trip, windows));
    }
    final demo = car.demo;
    final learnt = await _learn(drives, relearn, demo);
    if (stale()) return;
    await store.saveBaselines(car.id, learnt.checks.values);
    if (stale()) return;
    _learning = learnt;
    _drives = {for (final t in all) t.id: t};
    _relearn = relearn;
    _weatherAllowed = allowed;
    _weatherWaiting = waiting;
    _weatherLost = lost;
    _failed = false;
    _changed();
  }

  // Its own method, so that the isolate is sent these values and not this object.
  Future<CarLearning> _learn(
    List<DriveData> drives,
    Map<FaultFamily, DateTime> relearn,
    bool demo,
  ) => _work(() => learnCar(drives, relearn: relearn, demo: demo));

  Future<List<DriveWindow>> _windowsOf(String tripId) async {
    final saved = await store.windows(tripId);
    if (saved != null) return saved;
    final windows = await _build(
      await trips.samples(tripId),
      await trips.events(tripId),
    );
    await store.saveWindows(tripId, windows);
    return windows;
  }

  Future<List<DriveWindow>> _build(
    List<StoredSample> samples,
    List<TripEvent> events,
  ) => _work(() => buildWindows(samples, events));

  bool _online = true;

  Future<HourlyTemperature?> _weatherOf(Trip trip, bool allowed) async {
    final saved = await store.weather(trip.id);
    final place = trip.location;
    if (saved != null || !allowed || place == null || !_online) return saved;
    try {
      final hourly = await weather.hourly(
        place.lat,
        place.lon,
        trip.startedAt,
        trip.endedAt!,
      );
      if (hourly != null) await store.saveWeather(trip.id, hourly);
      return hourly;
    } catch (_) {
      // No internet: the other drives would only wait too. The next run tries.
      _online = false;
      return null;
    }
  }

  Future<void> allowWeather(bool allowed) async {
    await store.allowWeather(session.cars.owner, allowed);
    _weatherAllowed = allowed;
    _changed();
    await refresh();
  }

  /// Learns a family again from now on, after a repair (E4-US6).
  Future<void> learnAgain(FaultFamily family) =>
      _saveRelearn({..._relearn, family: DateTime.now().toUtc()});

  /// Takes [learnAgain] back: the drives before it count again.
  Future<void> undoLearnAgain(FaultFamily family) =>
      _saveRelearn({..._relearn}..remove(family));

  Future<void> _saveRelearn(Map<FaultFamily, DateTime> all) async {
    final car = session.selected;
    if (car == null) return;
    await store.saveRelearn(car.id, all);
    await refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSession);
    unawaited(_ended.cancel());
    super.dispose();
  }
}
