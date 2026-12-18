import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';
import 'package:pulsedrive/services/export/trip_csv.dart';

/// The format contract with the Python pipeline (ml/). Both sides test against
/// the same file; to regenerate it, run with UPDATE_GOLDEN=1.
const goldenPath = '../ml/tests/fixtures/pulsedrive_raw_v2.csv';

final t0 = DateTime.utc(2026, 12, 10, 8, 30);
DateTime at(int s) => t0.add(Duration(seconds: s));

TripExportData goldenData() => TripExportData(
  trip: Trip(
    id: 'trip-golden',
    vehicleId: 'car-1',
    supportedPids: const [0x05, 0x0C],
    startedAt: t0,
    endedAt: at(60),
    tzOffsetMin: 300,
    sampleCount: 2,
    tag: TripTag.normal,
    endReason: TripEndReason.engineOff,
    adapterName: 'OBDII',
    adapterIdentity: 'ELM327 v1.5',
    protocol: 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
    ecuSource: '7E8',
    restingVoltageV: 12.4,
    restingVoltageAt: at(-30),
    location: const TripLocation(lat: 33.6844, lon: 73.0479, accuracyM: 900),
    distanceKm: 0.5,
    appVersion: '0.4.0',
    milOn: false,
    dtcCount: 0,
    storedCodes: const [],
    pendingCodes: const [],
    scanAt: at(1),
  ),
  vehicle: Vehicle(
    id: 'car-1',
    name: 'Civic',
    make: 'Honda',
    model: 'Civic',
    year: 2021,
    transmission: Transmission.automatic,
    engineCc: 1500,
    createdAt: t0,
  ),
  samples: [
    StoredSample(
      pid: 0x0C,
      value: 812,
      quality: ObdSampleStatus.valid,
      requestedAt: at(2).subtract(const Duration(milliseconds: 40)),
      receivedAt: at(2),
      latencyMs: 40,
      ecuSource: '7E8',
    ),
    StoredSample(
      pid: 0x05,
      value: 64,
      quality: ObdSampleStatus.valid,
      requestedAt: at(3).subtract(const Duration(milliseconds: 35)),
      receivedAt: at(3),
      latencyMs: 35,
      ecuSource: '7E8',
    ),
  ],
  events: [
    TripEvent(at: at(0), type: TripEventType.state, value: 'idling'),
    TripEvent(at: at(4), type: TripEventType.ac, value: 'on'),
    TripEvent(
      at: at(5),
      type: TripEventType.label,
      value: 'shown=idling;actual=cityCruising',
    ),
    TripEvent(at: at(10), type: TripEventType.gapStart),
    TripEvent(at: at(20), type: TripEventType.gapEnd),
  ],
);

void main() {
  test('golden raw CSV matches the fixture', () {
    final text = TripCsv.raw(goldenData());
    final file = File(goldenPath);
    if (Platform.environment['UPDATE_GOLDEN'] == '1') {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(text);
    }
    expect(text, file.readAsStringSync());
  });
}
