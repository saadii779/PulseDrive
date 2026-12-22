// Adapted, with credit, from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/models/obd.dart. PulseDrive additions: fuel-system status (03), fuel level (2F),
// ECU voltage (42), relative and commanded throttle (45, 4C), outside air temperature
// (46), adapter battery voltage (ATRV) and polling tiers.

enum ObdConnectionStatus {
  disconnected,
  connecting,
  initializing,

  /// The ECU answers mode-01 requests.
  ready,

  /// The adapter answers but the ECU does not (ignition off). ATRV still works.
  ecuAsleep,

  /// The Bluetooth link dropped unexpectedly; the app is trying again.
  reconnecting,
  error,
}

/// Timings of the connection loops (design doc, section 1). Tests shorten them.
class ObdTimings {
  final Duration probeInterval;
  final Duration probeTimeout;
  final Duration asleepVoltageInterval;
  final Duration reconnectInterval;
  final Duration reconnectLimit;
  final int silentCyclesForAsleep;

  /// Per command of the engine-light check. Short, because polling waits behind
  /// it: an adapter that ignores 03 must not stall the trip for long.
  final Duration scanTimeout;

  const ObdTimings({
    this.probeInterval = const Duration(seconds: 5),
    this.probeTimeout = const Duration(seconds: 10),
    this.asleepVoltageInterval = const Duration(seconds: 10),
    this.reconnectInterval = const Duration(seconds: 5),
    this.reconnectLimit = const Duration(minutes: 3),
    this.silentCyclesForAsleep = 2,
    this.scanTimeout = const Duration(seconds: 3),
  });
}

enum ObdSampleStatus { valid, unsupported, noData, invalid, timeout }

/// What the recorder needs to know about the link to the car.
/// `ecuAsleep`: the adapter answers (it is powered from the OBD socket) but the ECU
/// does not, usually because the ignition is off.
enum LinkState { ecuAwake, ecuAsleep, adapterLost, closed }

/// How often a parameter is read. A serial ELM327 answers one request at a time,
/// so the fast signals are read every loop and slow ones only now and then.
enum PollTier {
  fast(Duration.zero),
  medium(Duration(seconds: 2)),
  slow(Duration(seconds: 4));

  final Duration interval;
  const PollTier(this.interval);
}

class ObdDevice {
  final String name;
  final String address;
  const ObdDevice({required this.name, required this.address});

  static const simulatedAddress = 'SIMULATED';

  /// The app's own pretend car, not hardware.
  bool get isSimulated => address == simulatedAddress;
}

enum ObdParameter {
  rpm(0x0C, 'Engine RPM', 'rpm', 2, 0, PollTier.fast),
  speed(0x0D, 'Vehicle speed', 'km/h', 1, 0, PollTier.fast),
  load(0x04, 'Engine load', '%', 1, 1, PollTier.fast),
  throttle(0x11, 'Throttle position', '%', 1, 1, PollTier.fast),
  coolant(0x05, 'Coolant temperature', '°C', 1, 0, PollTier.medium),
  shortTrim(0x06, 'Short fuel trim B1', '%', 1, 1, PollTier.medium),
  longTrim(0x07, 'Long fuel trim B1', '%', 1, 1, PollTier.medium),
  maf(0x10, 'Mass airflow', 'g/s', 2, 2, PollTier.medium),
  map(0x0B, 'Manifold pressure', 'kPa', 1, 0, PollTier.medium),
  intake(0x0F, 'Intake air temperature', '°C', 1, 0, PollTier.medium),
  relativeThrottle(0x45, 'Relative throttle', '%', 1, 1, PollTier.medium),
  commandedThrottle(0x4C, 'Commanded throttle', '%', 1, 1, PollTier.medium),
  batteryVoltage(-1, 'Battery voltage', 'V', 0, 2, PollTier.medium),
  fuelSystem(0x03, 'Fuel system', '', 2, 0, PollTier.slow),
  ambient(0x46, 'Outside air temperature', '°C', 1, 0, PollTier.slow),
  fuelLevel(0x2F, 'Fuel level', '%', 1, 0, PollTier.slow),
  moduleVoltage(0x42, 'ECU voltage', 'V', 2, 2, PollTier.slow);

  /// OBD-II mode 01 PID, or -1 for an adapter command.
  final int pid;
  final String label;
  final String unit;
  final int byteCount;
  final int decimals;
  final PollTier tier;
  const ObdParameter(
    this.pid,
    this.label,
    this.unit,
    this.byteCount,
    this.decimals,
    this.tier,
  );

  /// Battery voltage is measured by the adapter itself (ATRV), not the ECU,
  /// so every car supports it.
  bool get isAdapterCommand => pid < 0;
  String get pidHex => pid.toRadixString(16).padLeft(2, '0').toUpperCase();
  String get command => isAdapterCommand ? 'ATRV' : '01$pidHex';
}

/// One PID measurement, not a fabricated simultaneous multi-sensor snapshot.
/// The request and receipt times are kept because the 5-second windows are
/// built from readings taken one after another.
class ObdSample {
  final ObdParameter parameter;
  final double? value;
  final ObdSampleStatus status;
  final DateTime requestedAt;
  final DateTime receivedAt;
  final int latencyMs;
  final String? source;
  const ObdSample({
    required this.parameter,
    required this.value,
    required this.status,
    required this.requestedAt,
    required this.receivedAt,
    required this.latencyMs,
    this.source,
  });
}

/// Readable text for the fuel-system status (PID 03, byte A).
String fuelSystemLabel(int code) => switch (code) {
  1 => 'Open loop (warming up)',
  2 => 'Closed loop',
  4 => 'Open loop (load or deceleration)',
  8 => 'Open loop (system fault)',
  16 => 'Closed loop (sensor fault)',
  _ => 'Unknown',
};

/// Readable text for the protocol number from ATDPN.
String protocolLabel(String raw) {
  final code = raw.trim().toUpperCase().replaceFirst(RegExp(r'^A'), '');
  return switch (code) {
    '1' => 'SAE J1850 PWM',
    '2' => 'SAE J1850 VPW',
    '3' => 'ISO 9141-2',
    '4' => 'ISO 14230-4 KWP (5 baud init)',
    '5' => 'ISO 14230-4 KWP (fast init)',
    '6' => 'ISO 15765-4 CAN (11 bit, 500 kbaud)',
    '7' => 'ISO 15765-4 CAN (29 bit, 500 kbaud)',
    '8' => 'ISO 15765-4 CAN (11 bit, 250 kbaud)',
    '9' => 'ISO 15765-4 CAN (29 bit, 250 kbaud)',
    _ => raw.trim().isEmpty ? 'Unknown' : raw.trim(),
  };
}

/// Mode 01 PID 01: the engine light and how many trouble codes are stored.
class MilStatus {
  final bool milOn;
  final int dtcCount;
  const MilStatus({required this.milOn, required this.dtcCount});
}

/// The read-only check made at the start of each trip. A null field means that
/// part could not be read ("not checked"), which is different from "healthy".
class DtcScan {
  final bool? milOn;
  final int? dtcCount;
  final List<String>? stored;
  final List<String>? pending;
  final DateTime at;
  const DtcScan({
    required this.at,
    this.milOn,
    this.dtcCount,
    this.stored,
    this.pending,
  });
}
