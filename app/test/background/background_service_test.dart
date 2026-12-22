import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/services/background/background_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pulsedrive/service');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return switch (call.method) {
            'notificationsAllowed' => false,
            'requestNotifications' => true,
            'batteryUnrestricted' => true,
            _ => null,
          };
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('start, update, stop call the channel with text', () async {
    const service = AndroidBackgroundService(androidOnly: false);
    await service.start('Connecting to adapter');
    await service.update('Recording trip · 3 min');
    await service.stop();
    expect(calls.map((c) => c.method), ['start', 'update', 'stop']);
    expect(calls[0].arguments, {'text': 'Connecting to adapter'});
    expect(calls[1].arguments, {'text': 'Recording trip · 3 min'});
  });

  test('permission and battery queries return the platform answer', () async {
    const service = AndroidBackgroundService(androidOnly: false);
    expect(await service.notificationsAllowed(), isFalse);
    expect(await service.requestNotifications(), isTrue);
    expect(await service.batteryUnrestricted(), isTrue);
    await service.requestBatteryUnrestricted();
    expect(calls.last.method, 'requestBatteryUnrestricted');
  });

  test('off Android nothing is called', () async {
    const service = AndroidBackgroundService();
    await service.start('x');
    expect(await service.notificationsAllowed(), isTrue);
    expect(calls, isEmpty);
  });
}
