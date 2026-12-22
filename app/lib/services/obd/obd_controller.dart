// Adapted, with credit, from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/services/obd/obd_controller.dart. Kept: the connection, start-up and serial
// polling logic. PulseDrive changes:
// - support bitmaps 0100/0120/0140, protocol (ATDPN), VIN (0902), battery voltage (ATRV);
// - three polling tiers and a plain-text car report;
// - Step 3: two connection levels (adapter connected, ECU awake or asleep), resting
//   voltage with the ignition off, automatic reconnection after a Bluetooth drop, and
//   sample and link streams for the trip recorder. Background running is handled by
//   the foreground service, so the app no longer disconnects when it is paused.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/obd.dart';
import 'bluetooth_transport.dart';
import 'elm327_client.dart';
import 'obd_parser.dart';

/// App-scoped owner of the connection. Screens never create their own pollers.
class ObdController extends ChangeNotifier {
  ObdController({required this.transport, this.timings = const ObdTimings()}) {
    _client = Elm327Client(transport)..onDisconnected = _onLost;
  }

  final BluetoothTransport transport;
  final ObdTimings timings;
  late final Elm327Client _client;

  ObdConnectionStatus status = ObdConnectionStatus.disconnected;
  ObdDevice? device;
  List<ObdDevice> devices = [];
  bool loadingDevices = false;
  String? error;
  String? adapterIdentity;
  String? protocol;
  String? ecuSource;

  /// The car's VIN, when it gives one. Read once per connection.
  String? vin;

  /// The first ATRV reading with the ECU asleep, before the engine has run in this
  /// connection: the battery's resting voltage (E13).
  ObdSample? restingVoltage;

  /// Increments on each user connect; a reconnect after a drop keeps it.
  int connectionId = 0;

  /// The most recent engine-light check, for the car report.
  DtcScan? lastScan;

  final Set<int> _supportedPids = {};
  final Set<ObdParameter> _supported = {};
  final Map<ObdParameter, ObdSample> _samples = {};
  final _sampleOut = StreamController<ObdSample>.broadcast();
  final _linkOut = StreamController<LinkState>.broadcast();
  LinkState _link = LinkState.closed;
  int _generation = 0;
  bool _sessionActive = false;
  bool _discovered = false;
  bool _vinTried = false;
  bool _engineSeen = false;
  bool _disposed = false;
  Timer? _ageTimer;

  bool get isReady => status == ObdConnectionStatus.ready;
  bool get isBusy =>
      status == ObdConnectionStatus.connecting ||
      status == ObdConnectionStatus.initializing;

  /// Adapter connected, whether or not the ECU answers.
  bool get isConnected =>
      status == ObdConnectionStatus.ready ||
      status == ObdConnectionStatus.ecuAsleep;
  Map<ObdParameter, ObdSample> get samples => Map.unmodifiable(_samples);
  Set<ObdParameter> get supported => Set.unmodifiable(_supported);
  Set<int> get supportedPids => Set.unmodifiable(_supportedPids);
  Stream<ObdSample> get sampleStream => _sampleOut.stream;
  Stream<LinkState> get linkStream => _linkOut.stream;
  LinkState get link => _link;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _setStatus(ObdConnectionStatus next) {
    status = next;
    final mapped = switch (next) {
      ObdConnectionStatus.ready => LinkState.ecuAwake,
      ObdConnectionStatus.ecuAsleep => LinkState.ecuAsleep,
      ObdConnectionStatus.reconnecting => LinkState.adapterLost,
      ObdConnectionStatus.disconnected ||
      ObdConnectionStatus.error => LinkState.closed,
      ObdConnectionStatus.connecting ||
      ObdConnectionStatus.initializing => null,
    };
    if (mapped != null && mapped != _link) {
      _link = mapped;
      if (!_disposed) _linkOut.add(mapped);
    }
    _changed();
  }

  String _message(Object exception) => switch (exception) {
    PlatformException() => exception.message ?? 'Bluetooth operation failed.',
    ElmException() => exception.message,
    UnsupportedError() => exception.message ?? 'Not supported on this device.',
    _ => 'Operation failed. Check adapter power, pairing, and ignition.',
  };

  Future<void> loadDevices() async {
    if (loadingDevices || isBusy || isReady) return;
    loadingDevices = true;
    error = null;
    _changed();
    try {
      if (!transport.isSupported) {
        throw const ElmException('OBD Bluetooth requires an Android phone.');
      }
      if (!await transport.requestPermission()) {
        throw const ElmException(
          'Bluetooth permission was denied. Allow "Nearby devices" for PulseDrive.',
        );
      }
      devices = await transport.pairedDevices();
    } catch (exception) {
      devices = [];
      error = _message(exception);
    } finally {
      loadingDevices = false;
      _changed();
    }
  }

  Future<void> openSettings() async {
    try {
      await transport.openSettings();
    } catch (exception) {
      error = _message(exception);
      _changed();
    }
  }

  /// Connects to the adapter. Returns once the first ECU probe has answered or not,
  /// so the status is then `ready` (ignition on) or `ecuAsleep` (ignition off).
  Future<void> connect(ObdDevice selected) async {
    if (isBusy || _disposed) return;
    final generation = ++_generation;
    _ageTimer?.cancel();
    _sessionActive = false;
    device = selected;
    connectionId++;
    error = null;
    _samples.clear();
    _supported.clear();
    _supportedPids.clear();
    ecuSource = null;
    adapterIdentity = null;
    protocol = null;
    vin = null;
    restingVoltage = null;
    _discovered = false;
    _vinTried = false;
    _engineSeen = false;
    _setStatus(ObdConnectionStatus.connecting);
    try {
      // Claim the attempt before asynchronous cleanup so a second tap cannot
      // create another socket, and Disconnect can cancel this attempt too.
      await _client.disconnect();
      if (generation != _generation || _disposed) return;
      if (!selected.isSimulated && !await transport.requestPermission()) {
        throw const ElmException('Bluetooth permission was denied.');
      }
      if (generation != _generation) return;
      await _client.connect(selected.address);
      if (generation != _generation) return;
      _setStatus(ObdConnectionStatus.initializing);
      adapterIdentity = await _client.initialize();
      if (generation != _generation) return;
      _sessionActive = true;
      // Refresh the "seconds ago" labels even when no new reading arrives.
      _ageTimer = Timer.periodic(const Duration(seconds: 1), (_) => _changed());
      await _resume(generation);
    } catch (exception) {
      if (generation != _generation || _disposed) return;
      _sessionActive = false;
      await _client.disconnect();
      _ageTimer?.cancel();
      error = _message(exception);
      _setStatus(ObdConnectionStatus.error);
    }
  }

  /// Probes the ECU once and continues in the matching loop.
  Future<void> _resume(int generation) async {
    final reply = await _probe();
    if (generation != _generation) return;
    if (reply != null) {
      await _discover(generation, reply);
      if (generation != _generation) return;
      _setStatus(ObdConnectionStatus.ready);
      unawaited(_pollLoop(generation));
    } else {
      _setStatus(ObdConnectionStatus.ecuAsleep);
      unawaited(_asleepLoop(generation));
    }
  }

  /// 0100 answers with a support bitmap when the ECU is awake. With the ignition
  /// off the adapter says UNABLE TO CONNECT or NO DATA, which parses as no reply.
  Future<PidResponse?> _probe() async {
    final raw = await _client.command('0100', timeout: timings.probeTimeout);
    try {
      return ObdParser.select(
        ObdParser.responses(raw, 0, 4),
        source: ecuSource,
      );
    } on ElmException {
      return null;
    }
  }

  /// Support bitmaps, protocol and VIN: once per connection.
  Future<void> _discover(int generation, PidResponse first) async {
    if (_discovered) return;
    ecuSource = first.source;
    _supportedPids.addAll(ObdParser.supported(first.bytes));
    // 0x20 and 0x40 in a bitmap mean "the next 32 PIDs can be asked for".
    for (final base in [0x20, 0x40]) {
      if (!_supportedPids.contains(base)) break;
      final raw = await _client.command(
        '01${base.toRadixString(16).toUpperCase()}',
      );
      if (generation != _generation) return;
      try {
        final next = ObdParser.select(
          ObdParser.responses(raw, base, 4),
          source: ecuSource,
        );
        _supportedPids.addAll(ObdParser.supported(next.bytes, base: base));
      } on ElmException {
        break; // Some ECUs advertise a range they do not answer.
      }
    }
    protocol = protocolLabel(await _client.command('ATDPN'));
    if (generation != _generation) return;
    _supported.addAll(
      ObdParameter.values.where(
        (p) => p.isAdapterCommand || _supportedPids.contains(p.pid),
      ),
    );
    if (!_supported.any((p) => !p.isAdapterCommand)) {
      throw const ElmException(
        'The ECU exposes none of the live parameters PulseDrive reads.',
      );
    }
    if (!_vinTried) {
      _vinTried = true;
      try {
        final raw = await _client.command(
          '0902',
          timeout: timings.probeTimeout,
        );
        if (generation != _generation) return;
        vin = ObdParser.vin(raw);
      } on ElmException {
        // Many cars do not give a VIN. If the adapter timed out, the next request
        // fails too and the normal reconnect path takes over.
        vin = null;
      }
    }
    _discovered = true;
  }

  Future<ObdSample> _read(ObdParameter parameter) async {
    final requestedAt = DateTime.now();
    final watch = Stopwatch()..start();
    final raw = await _client.command(parameter.command);
    watch.stop();
    double? value;
    var quality = ObdSampleStatus.valid;
    if (raw.toUpperCase().contains('NO DATA')) {
      quality = ObdSampleStatus.noData;
    } else {
      try {
        value = parameter.isAdapterCommand
            ? ObdParser.voltage(raw)
            : ObdParser.decode(
                parameter,
                ObdParser.select(
                  ObdParser.responses(raw, parameter.pid, parameter.byteCount),
                  source: ecuSource,
                ).bytes,
              );
      } catch (_) {
        quality = ObdSampleStatus.invalid;
      }
    }
    return ObdSample(
      parameter: parameter,
      value: value,
      status: quality,
      requestedAt: requestedAt,
      receivedAt: DateTime.now(),
      latencyMs: watch.elapsedMilliseconds,
      source: parameter.isAdapterCommand ? 'adapter' : ecuSource,
    );
  }

  void _emit(ObdSample sample) {
    if (sample.parameter == ObdParameter.rpm &&
        sample.status == ObdSampleStatus.valid &&
        (sample.value ?? 0) > 0) {
      _engineSeen = true;
    }
    _samples[sample.parameter] = sample;
    if (!_disposed) _sampleOut.add(sample);
    _changed();
  }

  Future<void> _pollLoop(int generation) async {
    final lastRead = <ObdParameter, DateTime>{};
    var silentCycles = 0;
    try {
      while (!_disposed && generation == _generation && isReady) {
        var askedEcu = false;
        var ecuAnswered = false;
        for (final parameter in ObdParameter.values.where(
          _supported.contains,
        )) {
          if (generation != _generation || !isReady) return;
          final now = DateTime.now();
          final last = lastRead[parameter];
          if (last != null && now.difference(last) < parameter.tier.interval) {
            continue;
          }
          lastRead[parameter] = now;
          final sample = await _read(parameter);
          if (generation != _generation || !isReady) return;
          if (!parameter.isAdapterCommand) {
            askedEcu = true;
            if (sample.status == ObdSampleStatus.valid) ecuAnswered = true;
          }
          _emit(sample);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        if (askedEcu) silentCycles = ecuAnswered ? 0 : silentCycles + 1;
        if (silentCycles >= timings.silentCyclesForAsleep) {
          _setStatus(ObdConnectionStatus.ecuAsleep);
          unawaited(_asleepLoop(generation));
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } catch (_) {
      await _handleLoss(generation);
    }
  }

  /// Ignition off: keep reading the battery and wait for the ECU to wake.
  Future<void> _asleepLoop(int generation) async {
    var lastVoltage = DateTime.fromMillisecondsSinceEpoch(0);
    var lastProbe = DateTime.now(); // _resume or the poll loop has just asked
    final step = Duration(
      milliseconds: math.max(
        10,
        [
              timings.probeInterval,
              timings.asleepVoltageInterval,
              const Duration(milliseconds: 500),
            ].map((d) => d.inMilliseconds).reduce(math.min) ~/
            2,
      ),
    );
    try {
      while (!_disposed &&
          generation == _generation &&
          status == ObdConnectionStatus.ecuAsleep) {
        final now = DateTime.now();
        if (now.difference(lastVoltage) >= timings.asleepVoltageInterval) {
          lastVoltage = now;
          final sample = await _read(ObdParameter.batteryVoltage);
          if (generation != _generation) return;
          if (restingVoltage == null &&
              !_engineSeen &&
              sample.status == ObdSampleStatus.valid) {
            restingVoltage = sample;
          }
          _emit(sample);
        }
        if (DateTime.now().difference(lastProbe) >= timings.probeInterval) {
          lastProbe = DateTime.now();
          final reply = await _probe();
          if (generation != _generation) return;
          if (reply != null) {
            await _discover(generation, reply);
            if (generation != _generation) return;
            _setStatus(ObdConnectionStatus.ready);
            unawaited(_pollLoop(generation));
            return;
          }
        }
        await Future<void>.delayed(step);
      }
    } catch (_) {
      await _handleLoss(generation);
    }
  }

  void _onLost() => unawaited(_handleLoss(_generation));

  /// The link dropped (adapter reset while cranking, Bluetooth glitch, or a reply
  /// timed out). Reconnect every few seconds, keeping the same connection.
  Future<void> _handleLoss(int generation) async {
    if (generation != _generation || !_sessionActive || _disposed) return;
    final attempt = ++_generation;
    _setStatus(ObdConnectionStatus.reconnecting);
    final lostAt = DateTime.now();
    final address = device!.address;
    while (attempt == _generation && !_disposed) {
      await Future<void>.delayed(timings.reconnectInterval);
      if (attempt != _generation || _disposed) return;
      try {
        await _client.connect(address);
        if (attempt != _generation) return;
        adapterIdentity = await _client.initialize();
        if (attempt != _generation) return;
        await _resume(attempt);
        return;
      } catch (_) {
        if (attempt != _generation || _disposed) return;
        if (DateTime.now().difference(lostAt) >= timings.reconnectLimit) {
          _sessionActive = false;
          _ageTimer?.cancel();
          await _client.disconnect();
          error = 'Adapter lost. Reconnect when you are back in the car.';
          _setStatus(ObdConnectionStatus.disconnected);
          return;
        }
      }
    }
  }

  /// Read-only engine-light and trouble-code check (0101, 03, 07). Each part that
  /// cannot be read stays null; this never throws and never clears codes.
  Future<DtcScan> scanDtc() async {
    final at = DateTime.now().toUtc();
    Future<String?> ask(String command) async {
      try {
        return await _client.command(command, timeout: timings.scanTimeout);
      } on ElmException {
        return null;
      }
    }

    final mil = await ask('0101');
    final stored = await ask('03');
    final pending = await ask('07');
    final status = mil == null ? null : ObdParser.milStatus(mil);
    final scan = DtcScan(
      at: at,
      milOn: status?.milOn,
      dtcCount: status?.dtcCount,
      stored: stored == null ? null : ObdParser.dtcs(stored, service: 0x43),
      pending: pending == null ? null : ObdParser.dtcs(pending, service: 0x47),
    );
    lastScan = scan;
    _changed();
    return scan;
  }

  String _scanLine() {
    final scan = lastScan;
    if (scan == null || scan.milOn == null) {
      return 'Engine light: not checked yet';
    }
    final codes = scan.stored;
    final list = codes == null
        ? 'not read'
        : codes.isEmpty
        ? 'none'
        : codes.join(' ');
    return 'Engine light: ${scan.milOn! ? 'ON' : 'off'} · stored: $list';
  }

  /// Plain-text summary of what this car supports, to share with the team.
  String carReport() {
    String has(int pid) => _supportedPids.contains(pid) ? 'yes' : 'no';
    final pids = _supportedPids.toList()..sort();
    final hex = pids
        .map((p) => p.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    return [
      'PulseDrive car report',
      'Adapter: ${device?.name ?? '-'} (${adapterIdentity ?? '-'})',
      'Protocol: ${protocol ?? '-'}',
      'ECU: ${ecuSource ?? '-'}',
      'VIN (0902): ${vin ?? 'not given'}',
      _scanLine(),
      'MAF (10): ${has(0x10)} | MAP (0B): ${has(0x0B)}',
      'Throttle 11/45/4C: ${has(0x11)}/${has(0x45)}/${has(0x4C)}',
      'Outside temp (46): ${has(0x46)} | Fuel level (2F): ${has(0x2F)}',
      'ECU voltage (42): ${has(0x42)} | Fuel system (03): ${has(0x03)}',
      'All supported mode-01 PIDs (${pids.length}): $hex',
    ].join('\n');
  }

  Future<void> disconnect() async {
    _generation++;
    _sessionActive = false;
    _ageTimer?.cancel();
    vin = null;
    restingVoltage = null;
    lastScan = null;
    _setStatus(ObdConnectionStatus.disconnected);
    await _client.disconnect();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _sessionActive = false;
    _ageTimer?.cancel();
    unawaited(_client.disconnect());
    unawaited(_sampleOut.close());
    unawaited(_linkOut.close());
    super.dispose();
  }
}
