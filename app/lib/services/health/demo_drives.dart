import 'dart:math' as math;

import '../../models/obd.dart';
import '../../models/trip.dart';

class DemoDrive {
  const DemoDrive({
    required this.startedAt,
    required this.endedAt,
    required this.samples,
    required this.events,
    required this.restingVoltage,
  });
  final DateTime startedAt;
  final DateTime endedAt;
  final List<ObdSample> samples;
  final List<TripEvent> events;
  final double restingVoltage;
}

double _noise(math.Random r) =>
    math.sqrt(-2 * math.log(1 - r.nextDouble())) *
    math.cos(2 * math.pi * r.nextDouble());

/// Makes one healthy drive of a pretend petrol car. Learning from it shows that the
/// software works and says nothing about real cars.
DemoDrive demoDrive({
  required DateTime startedAt,
  required int seed,
  double minutes = 24,
  double outside = 30,
  bool ac = false,
}) {
  final r = math.Random(seed);
  final seconds = (minutes * 60).round();
  // No two healthy drives are quite the same.
  final coolantOff = _noise(r) * .5, voltOff = _noise(r) * .015;
  final trimOff = _noise(r) * .5, idleOff = _noise(r) * 6;
  final lights = 70 + r.nextInt(30);

  double speedAt(int s) {
    final part = s / seconds;
    if (part < .04 || part > .96) return 0;
    if (part > .42 && part < .68) return 92 + 6 * math.sin(s / 45);
    // Town: drive, stop at a light, drive on.
    final t = s % (lights + 45);
    if (t > lights) return 0;
    final up = math.min(t / 12, 1), stop = math.min((lights - t) / 10, 1);
    return 44 * math.min(up, stop) + 3 * math.sin(s / 9) * up * stop;
  }

  final samples = <ObdSample>[];
  void read(int s, int offsetMs, ObdParameter p, double value) {
    final at = startedAt.add(Duration(seconds: s, milliseconds: offsetMs));
    samples.add(
      ObdSample(
        parameter: p,
        value: double.parse(value.toStringAsFixed(p.decimals)),
        status: ObdSampleStatus.valid,
        requestedAt: at.subtract(const Duration(milliseconds: 60)),
        receivedAt: at,
        latencyMs: 60,
        source: p.isAdapterCommand ? 'adapter' : '7E8',
      ),
    );
  }

  var coolant = outside + 4.0;
  var speed = 0.0;
  for (var s = 0; s < seconds; s++) {
    final v = math.max(0.0, speedAt(s));
    final pull = (v - speed).clamp(-4, 4).toDouble();
    speed = v;
    final still = v < 2;
    final rpm = still
        ? 760 + (ac ? 70 : 0) + idleOff
        : 1050 + v * 19 + pull * 90;
    final load = (still ? 20 + (ac ? 5 : 0) : 26 + v * .27 + pull * 8)
        .clamp(8, 95)
        .toDouble();
    final slow = v < 20;
    final target =
        89.0 +
        coolantOff +
        math.max(0, outside - 25) * (slow ? .15 : .05) +
        (ac ? 1.5 : 0);
    coolant += (target - coolant) / (coolant < 75 ? 210 : 60);

    // About the pace of a cheap adapter: fast signals every 2.5 s or so.
    if (s % 5 == 0 || s % 5 == 2) {
      read(s, 0, ObdParameter.rpm, rpm + _noise(r) * 10);
      read(s, 90, ObdParameter.speed, v);
      read(s, 180, ObdParameter.load, load + _noise(r) * 1.2);
      read(s, 270, ObdParameter.throttle, 12 + v * .16 + math.max(0, pull) * 4);
    }
    if (s % 5 == 1) {
      read(s, 0, ObdParameter.coolant, coolant + _noise(r) * .3);
      read(s, 90, ObdParameter.shortTrim, _noise(r) * 1.5);
      read(s, 180, ObdParameter.longTrim, 1.5 + trimOff);
      read(s, 270, ObdParameter.maf, rpm * load * .00011 * 1.45);
      read(s, 360, ObdParameter.intake, outside + 7 + _noise(r) * .4);
    }
    if (s % 5 == 3) {
      read(
        s,
        0,
        ObdParameter.batteryVoltage,
        14.1 + voltOff - (ac ? .12 : 0) + _noise(r) * .03,
      );
      read(s, 90, ObdParameter.fuelSystem, coolant < 55 ? 1 : 2);
      read(s, 180, ObdParameter.ambient, outside);
    }
  }
  samples.sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
  return DemoDrive(
    startedAt: startedAt,
    endedAt: startedAt.add(Duration(seconds: seconds)),
    samples: samples,
    events: [
      TripEvent(
        at: startedAt.add(const Duration(seconds: 2)),
        type: TripEventType.ac,
        value: ac ? 'on' : 'off',
      ),
    ],
    restingVoltage: double.parse((12.6 + _noise(r) * .03).toStringAsFixed(2)),
  );
}

/// The [index]th drive of the demo car: two a day from [first], a calendar day, the
/// morning one without the AC and the hotter afternoon one with it.
DemoDrive demoCarDrive(int index, {required DateTime first, int seed = 1}) =>
    demoDrive(
      // 08:30 and 17:00 in Pakistan.
      startedAt: first.add(
        Duration(
          days: index ~/ 2,
          minutes: index.isEven ? 3 * 60 + 30 : 12 * 60,
        ),
      ),
      seed: seed * 1000 + index,
      outside: (index.isEven ? 27.0 : 33.0) + (seed + index) % 3 - 1,
      ac: index.isOdd,
    );
