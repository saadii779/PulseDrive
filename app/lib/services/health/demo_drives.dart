import 'dart:math' as math;

import '../../models/health.dart';
import '../../models/obd.dart';
import '../../models/trip.dart';

/// A pretend fault for the demo car.
enum DemoFault {
  none(Bi('Healthy car', 'ٹھیک گاڑی')),
  fan(Bi('Radiator fan failing', 'ریڈی ایٹر کا پنکھا خراب ہو رہا ہے')),
  thermostat(Bi('Thermostat stuck open', 'تھرموسٹیٹ کھلا رہ گیا')),
  alternator(Bi('Alternator getting weak', 'الٹرنیٹر کمزور ہو رہا ہے')),
  battery(Bi('Battery getting weak', 'بیٹری کمزور ہو رہی ہے')),
  vacuumLeak(Bi('Air leak at the intake', 'انٹیک میں ہوا کا اخراج')),
  idle(Bi('Dirty throttle body', 'تھروٹل باڈی میں کاربن'));

  const DemoFault(this.label);
  final Bi label;
}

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

/// Makes one drive of a pretend petrol car. The faults follow how the real ones
/// are described, not measurements, so finding them proves the software reacts and
/// nothing about real cars.
DemoDrive demoDrive({
  required DateTime startedAt,
  required int seed,
  double minutes = 24,
  double outside = 30,
  bool ac = false,
  DemoFault fault = DemoFault.none,

  /// 0 is healthy, 1 is the full fault.
  double strength = 0,
}) {
  final r = math.Random(seed);
  final seconds = (minutes * 60).round();
  double of(DemoFault f) => fault == f ? strength : 0;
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

  var coolant = outside + 4.0, heat = 0.0;
  var speed = 0.0;
  for (var s = 0; s < seconds; s++) {
    final v = math.max(0.0, speedAt(s));
    final pull = (v - speed).clamp(-4, 4).toDouble();
    speed = v;
    final still = v < 2;
    final rpm = still
        ? 760 + (ac ? 70 : 0) + idleOff + 170 * of(DemoFault.idle)
        : 1050 + v * 19 + pull * 90;
    final load = (still ? 20 + (ac ? 5 : 0) : 26 + v * .27 + pull * 8)
        .clamp(8, 95)
        .toDouble();
    final slow = v < 20;
    // A dead fan matters only when no wind blows through the radiator.
    heat += ((slow ? 14 * of(DemoFault.fan) : 0) - heat) / (slow ? 45 : 30);
    var target =
        89.0 +
        coolantOff +
        math.max(0, outside - 25) * (slow ? .15 : .05) +
        (ac ? 1.5 : 0);
    if (v > 50) {
      target -= .25 * (target - outside) * of(DemoFault.thermostat);
    } else {
      target -= .1 * (target - outside) * of(DemoFault.thermostat);
    }
    coolant +=
        (target - coolant) /
        (coolant < 75 ? 210 * (1 + of(DemoFault.thermostat)) : 60);

    // About the pace of a cheap adapter: fast signals every 2.5 s or so.
    if (s % 5 == 0 || s % 5 == 2) {
      read(s, 0, ObdParameter.rpm, rpm + _noise(r) * 10);
      read(s, 90, ObdParameter.speed, v);
      read(s, 180, ObdParameter.load, load + _noise(r) * 1.2);
      read(s, 270, ObdParameter.throttle, 12 + v * .16 + math.max(0, pull) * 4);
    }
    if (s % 5 == 1) {
      final leak = of(DemoFault.vacuumLeak);
      final trim =
          1.5 + trimOff + leak * (still ? 12 : (v < 60 ? 4 : .5));
      read(s, 0, ObdParameter.coolant, coolant + heat + _noise(r) * .3);
      read(s, 90, ObdParameter.shortTrim, _noise(r) * 1.5);
      read(s, 180, ObdParameter.longTrim, trim);
      read(s, 270, ObdParameter.maf, rpm * load * .00011 * 1.45);
      read(s, 360, ObdParameter.intake, outside + 7 + _noise(r) * .4);
    }
    if (s % 5 == 3) {
      final weak = of(DemoFault.alternator);
      read(
        s,
        0,
        ObdParameter.batteryVoltage,
        14.1 +
            voltOff -
            (ac ? .12 : 0) -
            weak * (ac ? .75 : .35) +
            _noise(r) * .03,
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
    restingVoltage: double.parse(
      (12.6 + _noise(r) * .03 - .6 * of(DemoFault.battery)).toStringAsFixed(2),
    ),
  );
}

/// Drives of a car that is healthy at first and then develops [fault], newest
/// last. Two drives a day, the afternoon one with the AC on.
List<DemoDrive> demoHistory(
  DemoFault fault, {
  required DateTime now,
  int healthy = 10,
  int later = 8,
  int seed = 1,
}) {
  final total = healthy + later;
  final today = DateTime.utc(now.year, now.month, now.day);
  return [
    for (var i = 0; i < total; i++)
      demoDrive(
        // 08:30 and 17:00 in Pakistan.
        startedAt: today
            .subtract(Duration(days: (total - 1 - i) ~/ 2 + 1))
            .add(
              (total - i).isEven
                  ? const Duration(hours: 3, minutes: 30)
                  : const Duration(hours: 12),
            ),
        seed: seed * 1000 + i,
        outside: ((total - i).isEven ? 27.0 : 33.0) + (seed + i) % 3 - 1,
        ac: (total - i).isOdd,
        fault: fault,
        strength: i < healthy ? 0 : math.min(1, (i - healthy + 1) / 4),
      ),
  ];
}
