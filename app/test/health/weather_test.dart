import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/services/health/weather.dart';

const answer = '''{"hourly":{"time":["2026-12-22T08:00","2026-12-22T09:00",
"2026-12-22T10:00"],"temperature_2m":[14.0,18.0,null]}}''';

void main() {
  final from = DateTime.utc(2026, 12, 22, 8, 15);
  final to = DateTime.utc(2026, 12, 22, 8, 45);

  test('temperature between two hours is read off a line', () async {
    final hourly = await OpenMeteo(get: (_) async => answer)
        .hourly(33.6844, 73.0479, from, to);
    expect(hourly!.at(from), 15);
    expect(hourly.at(DateTime.utc(2026, 12, 22, 11)), isNull);
    expect(HourlyTemperature.fromJson(hourly.toJson()).at(from), 15);
  });

  test('hours the service does not know yet stay unknown', () async {
    final hourly = await OpenMeteo(get: (_) async => answer)
        .hourly(33.7, 73, from, DateTime.utc(2026, 12, 22, 9, 30));
    expect(hourly, isNull);
  });

  test('only a rounded place and the dates are sent', () {
    final url = OpenMeteo.url(33.6844, 73.0479, from, to);
    expect(url.queryParameters, {
      'latitude': '33.7',
      'longitude': '73.0',
      'start_date': '2026-12-22',
      'end_date': '2026-12-22',
      'hourly': 'temperature_2m',
      'timezone': 'UTC',
    });
  });

  test('a drive near midnight asks for the next day too', () {
    final late = DateTime.utc(2026, 12, 22, 23, 30);
    expect(
      OpenMeteo.url(1, 1, late, late).queryParameters['end_date'],
      '2026-12-23',
    );
  });

  test('old drives come from the archive', () {
    final old = DateTime.utc(2024, 1, 5);
    expect(OpenMeteo.url(1, 1, old, old).host, 'archive-api.open-meteo.com');
  });
}
