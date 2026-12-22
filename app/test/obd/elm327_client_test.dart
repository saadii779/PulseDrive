import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/services/obd/elm327_client.dart';

import '../support/fake_car.dart';

void main() {
  test('joins replies split across Bluetooth packets', () async {
    final car = FakeCar(splitReplies: true);
    final client = Elm327Client(car);
    await client.connect(FakeCar.devices.first.address);
    expect(await client.initialize(), contains('ELM327'));
    expect(await client.command('010C'), contains('41 0C 1A F8'));
    await client.disconnect();
  });

  test('never sends a command that clears trouble codes', () async {
    final car = FakeCar();
    final client = Elm327Client(car);
    await client.connect(FakeCar.devices.first.address);
    expect(() => client.command('04'), throwsA(isA<ElmException>()));
    expect(car.sent, isNot(contains('04')));
    await client.disconnect();
  });

  test('read-only allow-list', () {
    for (final ok in ['ATRV', 'ATDPN', '010C', '0120', '0140', '03', '0902']) {
      expect(Elm327Client.isAllowed(ok), isTrue, reason: ok);
    }
    for (final blocked in ['04', 'ATMA', '2E1234', '1001', 'ATPP']) {
      expect(Elm327Client.isAllowed(blocked), isFalse, reason: blocked);
    }
  });
}
