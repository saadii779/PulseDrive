import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/background/background_service.dart';
import 'package:pulsedrive/services/health/weather.dart';
import 'package:pulsedrive/services/location/location_provider.dart';
import 'package:pulsedrive/services/storage/trip_repository.dart';

class FakeLocation implements LocationProvider {
  FakeLocation({this.fix, this.granted = true});

  TripLocation? fix;
  bool granted;
  int coarseCalls = 0;
  int permissionRequests = 0;

  @override
  Future<bool> hasPermission() async => granted;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return granted;
  }

  @override
  Future<TripLocation?> coarse({
    Duration timeLimit = const Duration(seconds: 20),
  }) async {
    coarseCalls++;
    return granted ? fix : null;
  }
}

/// Fails the first [failures] sample writes, as a full phone storage would.
class ThrowingTripRepository extends TripRepository {
  ThrowingTripRepository(super.db, {this.failures = 1});

  int failures;
  final rejected = <ObdSample>[];

  @override
  Future<void> appendSamples(String tripId, List<ObdSample> samples) async {
    if (failures > 0 && samples.isNotEmpty) {
      failures--;
      rejected.addAll(samples);
      throw Exception('database or disk is full');
    }
    return super.appendSamples(tripId, samples);
  }
}

/// Records what the app asks of the Android foreground service.
class FakeBackgroundService implements BackgroundService {
  FakeBackgroundService({this.failStart = false});

  /// Android refused the foreground service (for example, a permission was
  /// revoked, or the app was not in front).
  bool failStart;
  final calls = <String>[];
  final texts = <String>[];
  bool running = false;
  bool notifications = false;
  bool battery = false;

  @override
  Future<void> start(String text) async {
    calls.add('start');
    if (failStart) throw Exception('ForegroundServiceStartNotAllowedException');
    texts.add(text);
    running = true;
  }

  @override
  Future<void> update(String text) async {
    calls.add('update');
    texts.add(text);
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    running = false;
  }

  @override
  Future<bool> notificationsAllowed() async => notifications;

  @override
  Future<bool> requestNotifications() async {
    calls.add('requestNotifications');
    return notifications = true;
  }

  @override
  Future<bool> batteryUnrestricted() async => battery;

  @override
  Future<void> requestBatteryUnrestricted() async {
    calls.add('requestBatteryUnrestricted');
    battery = true;
  }
}

/// Outside temperature without internet: [celsius] at every hour.
class FakeWeather implements WeatherSource {
  FakeWeather({this.celsius = 30});
  double celsius;
  bool offline = false;
  int asked = 0;

  @override
  Future<HourlyTemperature?> hourly(
    double lat,
    double lon,
    DateTime from,
    DateTime to,
  ) async {
    asked++;
    if (offline) throw StateError('No internet');
    return HourlyTemperature([
      (from.subtract(const Duration(hours: 1)), celsius),
      (to.add(const Duration(hours: 1)), celsius),
    ]);
  }
}
