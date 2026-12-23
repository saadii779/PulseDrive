import 'package:pulsedrive/models/obd.dart';

/// Polls [condition] in real time; the OBD fakes answer on real timers.
Future<void> waitFor(
  bool Function() condition, {
  Duration limit = const Duration(seconds: 4),
}) async {
  final end = DateTime.now().add(limit);
  while (!condition() && DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Connection timings shortened from seconds to milliseconds for tests.
const fast = ObdTimings(
  probeInterval: Duration(milliseconds: 20),
  probeTimeout: Duration(milliseconds: 400),
  asleepVoltageInterval: Duration(milliseconds: 20),
  reconnectInterval: Duration(milliseconds: 20),
  reconnectLimit: Duration(milliseconds: 300),
  scanTimeout: Duration(milliseconds: 100),
);
