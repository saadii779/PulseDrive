import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/obd.dart';
import 'bluetooth_transport.dart';

/// A pretend adapter and petrol car, for trying the app without either. It
/// answers the same text a real ELM327 sends, so everything above it is the
/// real code. Its trips are tagged as tests and never teach the baseline.
class SimulatedCar implements BluetoothTransport {
  SimulatedCar({this.now = DateTime.now});

  static const device = ObdDevice(
    name: 'Simulated car',
    address: ObdDevice.simulatedAddress,
  );

  final DateTime Function() now;
  final _events = StreamController<BluetoothEvent>.broadcast();
  DateTime? _since;

  /// (seconds, km/h) through one loop: idle, town, a stop in traffic, highway.
  static const _route = [
    (0.0, 0.0), (15.0, 0.0), (30.0, 45.0), (60.0, 48.0), (70.0, 0.0), //
    (90.0, 0.0), (115.0, 92.0), (160.0, 96.0), (180.0, 0.0),
  ];

  /// Seconds with the ignition on before the engine starts.
  static const engineStart = 6.0;

  static double speedAt(double seconds) {
    if (seconds < engineStart) return 0;
    final t = (seconds - engineStart) % _route.last.$1;
    for (var i = 1; i < _route.length; i++) {
      final (t1, v1) = _route[i];
      if (t > t1) continue;
      final (t0, v0) = _route[i - 1];
      return v0 + (v1 - v0) * (t - t0) / (t1 - t0);
    }
    return 0;
  }

  static double rpmAt(double seconds) {
    if (seconds < engineStart) return 0;
    final v = speedAt(seconds);
    if (v < 3) return 760 + 12 * math.sin(seconds);
    final gear = v < 20
        ? 95.0
        : v < 40
        ? 55.0
        : v < 65
        ? 38.0
        : 26.0;
    return math.max(900, v * gear);
  }

  static String _hex(num v) =>
      v.round().clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();

  static String _word(num v) {
    final n = v.round().clamp(0, 0xFFFF);
    return '${_hex(n >> 8)} ${_hex(n & 0xFF)}';
  }

  String answer(String command) {
    final start = _since;
    final s = start == null
        ? 0.0
        : now().difference(start).inMilliseconds / 1000;
    final running = s >= engineStart;
    final speed = speedAt(s);
    final rpm = rpmAt(s);
    final pull = running ? speedAt(s + 1) - speed : 0.0;
    final load = running ? (22 + speed * .25 + pull * 9).clamp(8, 95) : 0;
    final throttle = running ? (13 + speed * .1 + pull * 5).clamp(10, 90) : 12;
    final warm = running ? s - engineStart : 0;
    final coolant = 91 - 56 * math.exp(-warm / 100) + math.sin(s / 20);
    final trim = 2 * math.sin(s / 7);
    String one(String pid, num a) => '7E8 03 41 $pid ${_hex(a)}';
    String two(String pid, num v) => '7E8 04 41 $pid ${_word(v)}';
    return switch (command) {
      'ATZ' => 'ELM327 v1.5 (simulated)',
      'ATE0' || 'ATL0' || 'ATS1' || 'ATH1' || 'ATSP0' => 'OK',
      'ATDPN' => 'A6',
      'ATRV' =>
        '${(running ? 14.1 + .08 * math.sin(s / 5) : 12.5).toStringAsFixed(1)}V',
      // 03-07, 0C, 0D, 0F-11, 20 | 2F, 40 | 42, 46
      '0100' => '7E8 06 41 00 3E 1B 80 01',
      '0120' => '7E8 06 41 20 00 02 00 01',
      '0140' => '7E8 06 41 40 44 00 00 00',
      '0101' => '7E8 06 41 01 00 07 65 04',
      '03' => '7E8 02 43 00',
      '07' => '7E8 02 47 00',
      '0103' => two('03', warm < 40 ? 0x0100 : 0x0200),
      '0104' => one('04', load * 2.55),
      '0105' => one('05', coolant + 40),
      '0106' => one('06', (trim + 100) * 1.28),
      '0107' => one('07', (1.6 + 100) * 1.28),
      '010C' => two('0C', rpm * 4),
      '010D' => one('0D', speed),
      '010F' => one('0F', 38 + 40),
      '0110' => two('10', rpm * load / 100 * .011 * 100),
      '0111' => one('11', throttle * 2.55),
      '012F' => one('2F', 128),
      '0142' => two('42', running ? 14050 : 12450),
      '0146' => one('46', 33 + 40),
      _ => 'NO DATA',
    };
  }

  @override
  bool get isSupported => true;
  @override
  Stream<BluetoothEvent> get events => _events.stream;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<List<ObdDevice>> pairedDevices() async => const [device];
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> connect(String address) async => _since = now();
  @override
  Future<void> disconnect() async {}

  @override
  Future<void> write(Uint8List bytes) async {
    final text = '${answer(ascii.decode(bytes).trim())}\r\r>';
    // About as slow as a cheap adapter.
    Future<void>.delayed(
      const Duration(milliseconds: 60),
      () => _events.add(BluetoothEvent('data', ascii.encode(text))),
    );
  }
}

/// Sends each connection to the phone's Bluetooth or to the simulated car.
class SwitchingTransport implements BluetoothTransport {
  SwitchingTransport({required this.phone, SimulatedCar? simulated})
    : simulated = simulated ?? SimulatedCar();

  final BluetoothTransport phone;
  final SimulatedCar simulated;
  late BluetoothTransport _active = phone;

  @override
  bool get isSupported => phone.isSupported;
  @override
  Future<bool> requestPermission() => phone.requestPermission();
  @override
  Future<List<ObdDevice>> pairedDevices() => phone.pairedDevices();
  @override
  Future<void> openSettings() => phone.openSettings();

  @override
  Stream<BluetoothEvent> get events => Stream.multi((out) {
    final subs = [
      for (final t in [phone, simulated])
        // Neither may speak for a link the other holds.
        t.events.listen(
          (e) {
            if (identical(t, _active)) out.add(e);
          },
          onError: (Object e) {
            if (identical(t, _active)) out.addError(e);
          },
        ),
    ];
    out.onCancel = () => Future.wait([for (final s in subs) s.cancel()]);
  });

  @override
  Future<void> connect(String address) {
    _active = address == ObdDevice.simulatedAddress ? simulated : phone;
    return _active.connect(address);
  }

  @override
  Future<void> write(Uint8List bytes) => _active.write(bytes);
  @override
  Future<void> disconnect() => _active.disconnect();
}
