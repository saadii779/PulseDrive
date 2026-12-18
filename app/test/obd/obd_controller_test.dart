import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/services/obd/obd_controller.dart';

import '../support/fake_car.dart';
import '../support/wait.dart';

ObdController controllerFor(FakeCar car) =>
    ObdController(transport: car, timings: fast);

void main() {
  test('connects, finds PIDs 01-60, and reads live values', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    await obd.loadDevices();
    expect(obd.devices.single.name, 'OBDII');

    await obd.connect(obd.devices.single);
    expect(obd.status, ObdConnectionStatus.ready, reason: obd.error);
    expect(obd.link, LinkState.ecuAwake);
    expect(obd.protocol, 'ISO 15765-4 CAN (11 bit, 500 kbaud)');
    expect(obd.ecuSource, '7E8');
    expect(obd.supportedPids, containsAll([0x10, 0x2F, 0x42, 0x46, 0x4C]));
    expect(obd.supported, contains(ObdParameter.batteryVoltage));
    expect(car.sent, containsAllInOrder(['0100', '0120', '0140', 'ATDPN']));

    await waitFor(
      () =>
          obd.samples[ObdParameter.rpm] != null &&
          obd.samples[ObdParameter.batteryVoltage] != null &&
          obd.samples[ObdParameter.ambient] != null,
    );
    expect(obd.samples[ObdParameter.rpm]!.value, 1726);
    expect(obd.samples[ObdParameter.batteryVoltage]!.value, 14.1);
    expect(obd.samples[ObdParameter.ambient]!.value, 30);
    final rpm = obd.samples[ObdParameter.rpm]!;
    expect(rpm.receivedAt.isBefore(rpm.requestedAt), isFalse);

    final report = obd.carReport();
    expect(report, contains('MAF (10): yes'));
    expect(report, contains('Outside temp (46): yes'));

    await obd.disconnect();
    expect(obd.status, ObdConnectionStatus.disconnected);
    obd.dispose();
  });

  test('a car without the 0x20 range is still read', () async {
    final car = FakeCar(supportedPids: {0x04, 0x05, 0x0C, 0x0D});
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    expect(obd.status, ObdConnectionStatus.ready);
    expect(car.sent, isNot(contains('0120')));
    expect(obd.supported, isNot(contains(ObdParameter.maf)));
    await obd.disconnect();
    obd.dispose();
  });

  test('a phone without Android Bluetooth gets a clear message', () async {
    final obd = controllerFor(FakeCar(supportedOnPhone: false));
    await obd.loadDevices();
    expect(obd.error, contains('Android'));
    obd.dispose();
  });

  test('ignition off connects as ecuAsleep with resting voltage', () async {
    final car = FakeCar()..ignitionOn = false;
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    expect(obd.status, ObdConnectionStatus.ecuAsleep, reason: obd.error);
    expect(obd.link, LinkState.ecuAsleep);
    await waitFor(() => obd.restingVoltage != null);
    expect(obd.restingVoltage!.value, 12.4);
    expect(obd.restingVoltage!.parameter, ObdParameter.batteryVoltage);
    await obd.disconnect();
    obd.dispose();
  });

  test('waking up switches to ready and discovers once', () async {
    final car = FakeCar()..ignitionOn = false;
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    car.ignitionOn = true;
    await waitFor(() => obd.status == ObdConnectionStatus.ready);
    expect(obd.status, ObdConnectionStatus.ready);
    car.ignitionOn = false;
    await waitFor(() => obd.status == ObdConnectionStatus.ecuAsleep);
    car.ignitionOn = true;
    await waitFor(() => obd.status == ObdConnectionStatus.ready);
    expect(obd.status, ObdConnectionStatus.ready);
    expect(car.sent.where((c) => c == '0120').length, 1);
    await obd.disconnect();
    obd.dispose();
  });

  test(
    'ignition off while ready goes back to ecuAsleep after 2 silent cycles',
    () async {
      final car = FakeCar();
      final obd = controllerFor(car);
      await obd.connect(FakeCar.devices.first);
      await waitFor(() => obd.samples[ObdParameter.rpm] != null);
      car.ignitionOn = false;
      await waitFor(() => obd.status == ObdConnectionStatus.ecuAsleep);
      expect(obd.status, ObdConnectionStatus.ecuAsleep);
      expect(obd.link, LinkState.ecuAsleep);
      await obd.disconnect();
      obd.dispose();
    },
  );

  test('resting voltage is not taken after the engine has run', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    await waitFor(() => obd.samples[ObdParameter.rpm] != null);
    car
      ..rpm = 0
      ..ignitionOn = false;
    await waitFor(() => obd.status == ObdConnectionStatus.ecuAsleep);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(obd.restingVoltage, isNull);
    await obd.disconnect();
    obd.dispose();
  });

  test('vin is read once per connection', () async {
    final car = FakeCar()..vin = 'MAT39100000000000';
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    expect(obd.vin, 'MAT39100000000000');
    await waitFor(() => obd.samples[ObdParameter.rpm] != null);
    expect(car.sent.where((c) => c == '0902').length, 1);
    expect(obd.carReport(), contains('VIN (0902): MAT39100000000000'));
    await obd.disconnect();
    expect(obd.vin, isNull);
    obd.dispose();
  });

  test('no VIN leaves vin null and still ready', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    expect(obd.vin, isNull);
    expect(obd.status, ObdConnectionStatus.ready);
    expect(obd.carReport(), contains('VIN (0902): not given'));
    await obd.disconnect();
    obd.dispose();
  });

  test('adapter drop reconnects and keeps connectionId', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    final links = <LinkState>[];
    final sub = obd.linkStream.listen(links.add);
    await obd.connect(FakeCar.devices.first);
    final id = obd.connectionId;
    await waitFor(() => obd.samples[ObdParameter.rpm] != null);
    car.dropConnection();
    await waitFor(() => obd.status == ObdConnectionStatus.reconnecting);
    expect(obd.status, ObdConnectionStatus.reconnecting);
    await waitFor(() => obd.status == ObdConnectionStatus.ready);
    expect(obd.status, ObdConnectionStatus.ready);
    expect(car.connectCount, 2);
    expect(obd.connectionId, id);
    expect(links, [
      LinkState.ecuAwake,
      LinkState.adapterLost,
      LinkState.ecuAwake,
    ]);
    await sub.cancel();
    await obd.disconnect();
    obd.dispose();
  });

  test('reconnect gives up after the limit', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    await waitFor(() => obd.samples[ObdParameter.rpm] != null);
    car
      ..refuseConnect = true
      ..dropConnection();
    await waitFor(() => obd.status == ObdConnectionStatus.disconnected);
    expect(obd.status, ObdConnectionStatus.disconnected);
    expect(obd.link, LinkState.closed);
    expect(obd.error, contains('Adapter lost'));
    obd.dispose();
  });

  test('user disconnect does not reconnect', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    await obd.disconnect();
    car.dropConnection();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(car.connectCount, 1);
    expect(obd.status, ObdConnectionStatus.disconnected);
    expect(obd.link, LinkState.closed);
    obd.dispose();
  });

  test('sampleStream emits every polled sample', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    final seen = <ObdSample>[];
    final sub = obd.sampleStream.listen(seen.add);
    await obd.connect(FakeCar.devices.first);
    await waitFor(() => seen.length >= 20);
    final rpm = seen.where((s) => s.parameter == ObdParameter.rpm).toList();
    expect(rpm, isNotEmpty);
    expect(rpm.first.value, 1726);
    expect(
      seen.map((s) => s.parameter).toSet(),
      containsAll([ObdParameter.speed, ObdParameter.coolant]),
    );
    await sub.cancel();
    await obd.disconnect();
    obd.dispose();
  });

  test('each user connect gets a new connectionId', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    final first = obd.connectionId;
    await obd.disconnect();
    await obd.connect(FakeCar.devices.first);
    expect(obd.connectionId, first + 1);
    await obd.disconnect();
    obd.dispose();
  });

  test('link stays closed until the adapter is initialized', () async {
    final car = FakeCar();
    final obd = controllerFor(car);
    final links = <LinkState>[];
    final sub = obd.linkStream.listen(links.add);
    unawaited(obd.connect(FakeCar.devices.first));
    expect(obd.link, LinkState.closed);
    await waitFor(() => obd.status == ObdConnectionStatus.ready);
    expect(links.first, LinkState.ecuAwake);
    await sub.cancel();
    await obd.disconnect();
    obd.dispose();
  });

  test('scanDtc reads MIL and codes', () async {
    final car = FakeCar()
      ..milOn = true
      ..storedCodes = ['P0133'];
    final obd = controllerFor(car);
    await obd.connect(FakeCar.devices.first);
    final scan = await obd.scanDtc();
    expect(scan.milOn, isTrue);
    expect(scan.dtcCount, 1);
    expect(scan.stored, ['P0133']);
    expect(scan.pending, isEmpty);
    expect(car.sent, isNot(contains('04')));
    expect(obd.carReport(), contains('Engine light: ON · stored: P0133'));
    await obd.disconnect();
    obd.dispose();
  });

  test('car report says when the engine light was not checked', () async {
    final obd = controllerFor(FakeCar());
    await obd.connect(FakeCar.devices.first);
    expect(obd.carReport(), contains('Engine light: not checked yet'));
    await obd.disconnect();
    obd.dispose();
  });
}
