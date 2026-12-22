import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/export/trip_csv.dart';

final t0 = DateTime.utc(2026, 12, 10, 8, 30);
DateTime at(num s) => t0.add(Duration(milliseconds: (s * 1000).round()));

final civic = Vehicle(
  id: 'car-1',
  name: 'Civic',
  make: 'Honda',
  model: 'Civic',
  year: 2021,
  transmission: Transmission.automatic,
  engineCc: 1500,
  createdAt: t0,
);

Trip trip({String? note, String name = 'Civic'}) => Trip(
  id: 'trip-1',
  vehicleId: 'car-1',
  supportedPids: const [0x05, 0x0C],
  startedAt: t0,
  endedAt: at(60),
  tzOffsetMin: 300,
  sampleCount: 3,
  tag: TripTag.normal,
  endReason: TripEndReason.engineOff,
  adapterName: 'OBDII',
  protocol: 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
  ecuSource: '7E8',
  restingVoltageV: 12.4,
  restingVoltageAt: at(-30),
  location: const TripLocation(lat: 33.6844, lon: 73.0479, accuracyM: 900),
  distanceKm: 0.5,
  note: note,
  appVersion: '0.3.0',
);

StoredSample s(int pid, double? v, num seconds) => StoredSample(
  pid: pid,
  value: v,
  quality: v == null ? ObdSampleStatus.noData : ObdSampleStatus.valid,
  requestedAt: at(seconds - 0.05),
  receivedAt: at(seconds),
  latencyMs: 50,
  ecuSource: pid < 0 ? 'adapter' : '7E8',
);

/// A minimal RFC 4180 reader: commas, quotes and doubled quotes.
List<List<String>> parseCsv(String text) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"' && i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (c == '"') {
        quoted = false;
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n') {
      row.add(cell.toString());
      cell.clear();
      rows.add(row);
      row = <String>[];
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) {
    row.add(cell.toString());
    rows.add(row);
  }
  return rows;
}

const header =
    'kind,time_utc,time_ms,requested_ms,latency_ms,name,pid,value,unit,quality,ecu_source';

void main() {
  test('raw has metadata, header and time-ordered rows', () {
    final data = TripExportData(
      trip: trip(),
      vehicle: civic,
      samples: [s(0x0C, 800, 0), s(0x05, 83, 1), s(-1, 14.1, 3)],
      events: [TripEvent(at: at(2), type: TripEventType.ac, value: 'on')],
    );
    final lines = TripCsv.raw(data).trim().split('\n');
    expect(lines.first, '# car: Civic');
    expect(lines, contains('# transmission: automatic'));
    expect(lines, contains('# resting_voltage_v: 12.4'));
    expect(lines, contains('# lat: 33.6844'));
    expect(lines, contains('# end_reason: engine_off'));
    final body = lines.where((l) => !l.startsWith('#')).toList();
    expect(body.first, header);
    expect(body[1], startsWith('sample,2026-12-10T08:30:00.000Z,'));
    expect(body[1], contains(',rpm,0C,800,rpm,valid,7E8'));
    expect(body[2], contains(',coolant,05,83,degC,valid,7E8'));
    expect(body[3], startsWith('event,2026-12-10T08:30:02.000Z,'));
    expect(body[3], contains(',ac,,on,'));
    expect(body[4], contains(',batteryVoltage,ATRV,14.1,V,valid,adapter'));
  });

  test('note with comma quote newline stays one line', () {
    final data = TripExportData(
      trip: trip(note: 'fan, "loud"\nafter wash'),
      vehicle: civic,
      samples: [s(0x0C, 800, 0)],
      events: [
        TripEvent(at: at(1), type: TripEventType.note, value: 'idle, "rough"'),
      ],
    );
    final text = TripCsv.raw(data);
    final noteLines = text.split('\n').where((l) => l.startsWith('# note:'));
    expect(noteLines, ['# note: fan, "loud" after wash']);
    final body = text.split('\n').where((l) => !l.startsWith('#')).join('\n');
    final rows = parseCsv(body);
    expect(rows.every((r) => r.length == 11), isTrue, reason: '$rows');
    expect(rows.last[7], 'idle, "rough"');
  });

  test('grid blanks values 5 s old', () {
    final data = TripExportData(
      trip: trip(),
      vehicle: civic,
      samples: [s(0x05, 80, 0), s(0x0C, 800, 6)],
      events: const [],
    );
    final rows = parseCsv(TripCsv.grid(data).trim());
    expect(rows.first, ['time_utc', 't_s', 'rpm', 'coolant', 'ac']);
    final coolant = [for (final r in rows.skip(1)) r[3]];
    expect(coolant, ['80', '80', '80', '80', '80', '', '']);
    expect(rows[1][0], '2026-12-10T08:30:00.000Z');
    expect(rows.last[1], '6');
    expect(rows.last[2], '800');
  });

  test('grid ac column follows events', () {
    final data = TripExportData(
      trip: trip(),
      vehicle: civic,
      samples: [for (var i = 0; i <= 4; i++) s(0x0C, 800, i)],
      events: [
        TripEvent(at: at(1.5), type: TripEventType.ac, value: 'on'),
        TripEvent(at: at(3), type: TripEventType.ac, value: 'off'),
      ],
    );
    final rows = parseCsv(TripCsv.grid(data).trim());
    expect(
      [for (final r in rows.skip(1)) r.last],
      ['unknown', 'unknown', 'on', 'off', 'off'],
    );
  });

  test('baseName uses local time and safe car name', () {
    final alto = civic.copyWith(name: 'Alto VXR');
    final data = TripExportData(
      trip: trip(),
      vehicle: alto,
      samples: const [],
      events: const [],
    );
    expect(TripCsv.baseName(data), 'Alto_VXR_2026-12-10_1330');
  });
}
