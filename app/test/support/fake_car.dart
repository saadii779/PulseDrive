import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/services/obd/bluetooth_transport.dart';

/// Builds a 4-byte support bitmap reply for PIDs base+1 .. base+32.
String bitmapReply(int base, Set<int> pids) {
  var mask = 0;
  for (final pid in pids) {
    final bit = pid - base - 1;
    if (bit >= 0 && bit < 32) mask |= 1 << (31 - bit);
  }
  final hex = mask.toRadixString(16).padLeft(8, '0').toUpperCase();
  final bytes = [for (var i = 0; i < 8; i += 2) hex.substring(i, i + 2)];
  final pid = base.toRadixString(16).padLeft(2, '0').toUpperCase();
  return '7E8 06 41 $pid ${bytes.join(' ')}';
}

/// The 3-frame ISO-TP reply a CAN car gives to 0902 (VIN), with ATH1/ATS1.
String vinReply(String vin) {
  final bytes = [0x49, 0x02, 0x01, ...vin.codeUnits];
  String hex(Iterable<int> b) =>
      b.map((v) => v.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
  return '7E8 10 14 ${hex(bytes.sublist(0, 6))}\r'
      '7E8 21 ${hex(bytes.sublist(6, 13))}\r'
      '7E8 22 ${hex(bytes.sublist(13, 20))}';
}

/// An ELM327 and a petrol car, answering like a real adapter with ATS1/ATH1.
/// The adapter keeps answering with the ignition off (it is powered from the
/// OBD socket), but the ECU does not.
class FakeCar implements BluetoothTransport {
  FakeCar({
    Set<int>? supportedPids,
    this.splitReplies = true,
    this.supportedOnPhone = true,
  }) : supportedPids =
           supportedPids ??
           {
             0x03, 0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0F, 0x10,
             0x11, 0x20, 0x2F, 0x40, 0x42, 0x45, 0x46, 0x4C, //
           };

  final Set<int> supportedPids;
  final bool splitReplies;
  final bool supportedOnPhone;
  final sent = <String>[];

  bool ignitionOn = true;
  double rpm = 1726;
  String? vin;
  double restingVolts = 12.4;
  double runningVolts = 14.1;
  bool refuseConnect = false;
  int connectCount = 0;

  /// Engine light and trouble codes the car reports (0101, 03, 07).
  bool milOn = false;
  List<String> storedCodes = [];
  List<String> pendingCodes = [];

  /// The adapter never answers 03, as some clones do.
  bool scanTimeout = false;

  static String _hex(int v) =>
      v.toRadixString(16).padLeft(2, '0').toUpperCase();

  /// 'P0133' -> 01 33; 'U0123' -> C1 23.
  static String _codeBytes(String code) {
    final a =
        ('PCBU'.indexOf(code[0]) << 6) |
        (int.parse(code[1]) << 4) |
        int.parse(code[2], radix: 16);
    return '${_hex(a)} ${code.substring(3, 5).toUpperCase()}';
  }

  static String _codesReply(int service, List<String> codes) {
    final body = [
      _hex(service),
      _hex(codes.length),
      for (final c in codes) _codeBytes(c),
    ].join(' ');
    final length = 2 + codes.length * 2;
    return '7E8 ${_hex(length)} $body';
  }

  /// The Bluetooth link drops, as when an adapter resets during cranking.
  void dropConnection() =>
      _events.add(const BluetoothEvent('disconnected', null));

  String _rpmReply() {
    final raw = (rpm * 4).round().clamp(0, 0xFFFF);
    final a = (raw >> 8).toRadixString(16).padLeft(2, '0').toUpperCase();
    final b = (raw & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
    return '7E8 04 41 0C $a $b';
  }

  String _answer(String command) {
    final ecu = command.startsWith('01') || command == '0902';
    if (ecu && !ignitionOn) return 'SEARCHING...\rUNABLE TO CONNECT';
    if (command == 'ATRV') {
      return '${(ignitionOn && rpm > 0 ? runningVolts : restingVolts).toStringAsFixed(1)}V';
    }
    if (command == '010C') return _rpmReply();
    if (command == '0902') return vin == null ? 'NO DATA' : vinReply(vin!);
    if (command == '0101') {
      final a = (milOn ? 0x80 : 0) | storedCodes.length;
      return '7E8 06 41 01 ${_hex(a)} 07 65 04';
    }
    if (command == '03') return _codesReply(0x43, storedCodes);
    if (command == '07') return _codesReply(0x47, pendingCodes);
    return reply(command);
  }

  final _events = StreamController<BluetoothEvent>.broadcast();

  static const devices = [
    ObdDevice(name: 'OBDII', address: '00:1D:A5:68:98:8B'),
  ];

  String reply(String command) => switch (command) {
    'ATZ' => 'ELM327 v1.5',
    'ATE0' || 'ATL0' || 'ATS1' || 'ATH1' || 'ATSP0' => 'OK',
    'ATDPN' => 'A6',
    'ATRV' => '12.6V',
    '0100' => 'SEARCHING...\r${bitmapReply(0x00, supportedPids)}',
    '0120' => bitmapReply(0x20, supportedPids),
    '0140' => bitmapReply(0x40, supportedPids),
    '010C' => '7E8 04 41 0C 1A F8', // 1726 rpm
    '010D' => '7E8 03 41 0D 32', // 50 km/h
    '0104' => '7E8 03 41 04 66', // 40 % load
    '0111' => '7E8 03 41 11 33', // 20 % throttle
    '0105' => '7E8 03 41 05 7B', // 83 °C
    '0106' => '7E8 03 41 06 85', // +3.9 %
    '0107' => '7E8 03 41 07 7E', // -1.6 %
    '0110' => '7E8 04 41 10 01 F4', // 5.00 g/s
    '010B' => '7E8 03 41 0B 21', // 33 kPa
    '010F' => '7E8 03 41 0F 46', // 30 °C
    '0145' => '7E8 03 41 45 0A',
    '014C' => '7E8 03 41 4C 0D',
    '0103' => '7E8 04 41 03 02 00', // closed loop
    '0146' => '7E8 03 41 46 46', // 30 °C outside
    '012F' => '7E8 03 41 2F 80', // 50 %
    '0142' => '7E8 04 41 42 37 14', // 14.10 V
    _ => 'NO DATA',
  };

  @override
  bool get isSupported => supportedOnPhone;
  @override
  Stream<BluetoothEvent> get events => _events.stream;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<List<ObdDevice>> pairedDevices() async => devices;
  @override
  Future<void> openSettings() async {}
  @override
  Future<void> connect(String address) async {
    connectCount++;
    if (refuseConnect) throw Exception('read failed, socket might closed');
  }

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> write(Uint8List bytes) async {
    final command = ascii.decode(bytes).trim();
    sent.add(command);
    if (scanTimeout && command == '03') return; // no reply, no prompt
    final text = '${_answer(command)}\r\r>';
    Future<void>.delayed(const Duration(milliseconds: 1), () {
      if (splitReplies && text.length > 6) {
        // Real adapters split replies across Bluetooth packets.
        _events.add(BluetoothEvent('data', ascii.encode(text.substring(0, 5))));
        _events.add(BluetoothEvent('data', ascii.encode(text.substring(5))));
      } else {
        _events.add(BluetoothEvent('data', ascii.encode(text)));
      }
    });
  }
}
