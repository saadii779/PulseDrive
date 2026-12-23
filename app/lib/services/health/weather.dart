import 'dart:convert';
import 'dart:io';

/// Outside temperature by the hour, for a place and time.
class HourlyTemperature {
  const HourlyTemperature(this.hours);

  /// (UTC time, °C), in time order.
  final List<(DateTime, double)> hours;

  /// Between two hours the temperature is read off a straight line, as training
  /// does (ml/pulsedrive_ml/weather.py). Null outside the hours known.
  double? at(DateTime time) {
    for (var i = 1; i < hours.length; i++) {
      final (t0, v0) = hours[i - 1];
      final (t1, v1) = hours[i];
      if (time.isBefore(t0) || time.isAfter(t1)) continue;
      final share =
          time.difference(t0).inMilliseconds / t1.difference(t0).inMilliseconds;
      return v0 + (v1 - v0) * share;
    }
    return null;
  }

  String toJson() => jsonEncode([
    for (final (t, v) in hours) [t.millisecondsSinceEpoch, v],
  ]);

  factory HourlyTemperature.fromJson(String text) => HourlyTemperature([
    for (final row in (jsonDecode(text) as List).cast<List<dynamic>>())
      (
        DateTime.fromMillisecondsSinceEpoch(row[0] as int, isUtc: true),
        (row[1] as num).toDouble(),
      ),
  ]);
}

abstract interface class WeatherSource {
  /// Null when the weather is not known yet; throws when it cannot be reached.
  Future<HourlyTemperature?> hourly(
    double lat,
    double lon,
    DateTime from,
    DateTime to,
  );
}

/// Open-Meteo: free, no key, no account. It is sent a place rounded to 0.1 degree
/// (about 11 km) and a date, nothing about the car or its owner.
class OpenMeteo implements WeatherSource {
  const OpenMeteo({this.get = _get});

  final Future<String> Function(Uri url) get;

  static Future<String> _get(Uri url) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(url);
      final response = await request.close();
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw HttpException('Weather answered ${response.statusCode}');
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  static Uri url(double lat, double lon, DateTime from, DateTime to) {
    String day(DateTime t) => t.toUtc().toIso8601String().substring(0, 10);
    // The forecast service keeps about three months; older days are archived.
    final old = DateTime.now().difference(from) > const Duration(days: 80);
    return Uri.https(
      old ? 'archive-api.open-meteo.com' : 'api.open-meteo.com',
      old ? '/v1/archive' : '/v1/forecast',
      {
        'latitude': lat.toStringAsFixed(1),
        'longitude': lon.toStringAsFixed(1),
        'start_date': day(from),
        // The hour after the drive may be on the next day.
        'end_date': day(to.add(const Duration(hours: 1))),
        'hourly': 'temperature_2m',
        'timezone': 'UTC',
      },
    );
  }

  @override
  Future<HourlyTemperature?> hourly(
    double lat,
    double lon,
    DateTime from,
    DateTime to,
  ) async {
    final json = jsonDecode(await get(url(lat, lon, from, to))) as Map;
    final hourly = json['hourly'] as Map?;
    final times = hourly?['time'] as List? ?? const [];
    final values = hourly?['temperature_2m'] as List? ?? const [];
    final out = HourlyTemperature([
      for (var i = 0; i < times.length && i < values.length; i++)
        if (values[i] != null)
          (
            DateTime.parse('${times[i]}Z'),
            (values[i] as num).toDouble(),
          ),
    ]);
    return out.at(from) == null || out.at(to) == null ? null : out;
  }
}
