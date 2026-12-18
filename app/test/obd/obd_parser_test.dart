import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/services/obd/elm327_client.dart';
import 'package:pulsedrive/services/obd/obd_parser.dart';

double decode(ObdParameter p, String raw) => ObdParser.decode(
  p,
  ObdParser.select(ObdParser.responses(raw, p.pid, p.byteCount)).bytes,
);

void main() {
  group('decoding', () {
    test('engine and speed', () {
      expect(decode(ObdParameter.rpm, '7E8 04 41 0C 1A F8'), 1726);
      expect(decode(ObdParameter.speed, '7E8 03 41 0D 32'), 50);
    });

    test('temperatures use the -40 offset', () {
      expect(decode(ObdParameter.coolant, '7E8 03 41 05 7B'), 83);
      expect(decode(ObdParameter.ambient, '7E8 03 41 46 46'), 30);
    });

    test('fuel trims are centred on 128', () {
      expect(decode(ObdParameter.shortTrim, '7E8 03 41 06 80'), 0);
      expect(
        decode(ObdParameter.longTrim, '7E8 03 41 07 9A'),
        closeTo(20.3, 0.1),
      );
    });

    test('airflow, ECU voltage and percentages', () {
      expect(decode(ObdParameter.maf, '7E8 04 41 10 01 F4'), 5.0);
      expect(decode(ObdParameter.moduleVoltage, '7E8 04 41 42 37 14'), 14.1);
      expect(
        decode(ObdParameter.fuelLevel, '7E8 03 41 2F 80'),
        closeTo(50.2, 0.1),
      );
      expect(
        decode(ObdParameter.commandedThrottle, '7E8 03 41 4C 0D'),
        closeTo(5.1, 0.1),
      );
    });

    test('fuel system status reads bank 1', () {
      final code = decode(ObdParameter.fuelSystem, '7E8 04 41 03 02 00');
      expect(fuelSystemLabel(code.round()), 'Closed loop');
    });
  });

  test('adapter battery voltage from ATRV', () {
    expect(ObdParser.voltage('12.6V'), 12.6);
    expect(ObdParser.voltage(' 14.32 V\r'), 14.32);
    expect(() => ObdParser.voltage('?'), throwsA(isA<ElmException>()));
  });

  test('support bitmaps cover the right PID range', () {
    expect(ObdParser.supported([0x80, 0, 0, 0x01]), {0x01, 0x20});
    expect(ObdParser.supported([0x40, 0, 0, 0], base: 0x40), {0x42});
  });

  test('prefers the engine ECU 7E8 when several ECUs answer', () {
    final replies = ObdParser.responses(
      '7E9 03 41 05 50\r7E8 03 41 05 7B',
      0x05,
      1,
    );
    expect(ObdParser.select(replies).source, '7E8');
  });

  test('protocol labels', () {
    expect(protocolLabel('A6'), 'ISO 15765-4 CAN (11 bit, 500 kbaud)');
    expect(protocolLabel('3'), 'ISO 9141-2');
  });

  group('VIN (0902)', () {
    test('vin parses a 3-frame CAN reply', () {
      expect(
        ObdParser.vin(
          '7E8 10 14 49 02 01 4D 41 54\r'
          '7E8 21 33 39 31 30 30 30 30\r'
          '7E8 22 30 30 30 30 30 30 30',
        ),
        'MAT39100000000000',
      );
    });

    test('vin prefers 7E8 when another ECU also answers', () {
      expect(
        ObdParser.vin(
          '7E9 03 7F 09 12\r'
          '7E8 10 14 49 02 01 4A 48 4D\r'
          '7E8 21 47 45 38 48 35 39 44\r'
          '7E8 22 43 30 31 32 33 34 35',
        ),
        'JHMGE8H59DC012345',
      );
    });

    test('vin parses ISO 9141 lines', () {
      // VIN JHMGE8H59DC012345: 3 padding bytes then 17 characters, 4 per message.
      expect(
        ObdParser.vin(
          '48 6B 10 49 02 01 00 00 00 4A 8F\r'
          '48 6B 10 49 02 02 48 4D 47 45 11\r'
          '48 6B 10 49 02 03 38 48 35 39 22\r'
          '48 6B 10 49 02 04 44 43 30 31 33\r'
          '48 6B 10 49 02 05 32 33 34 35 44',
        ),
        'JHMGE8H59DC012345',
      );
    });

    test('vin rejects garbage', () {
      expect(ObdParser.vin('NO DATA'), isNull);
      expect(ObdParser.vin('SEARCHING...\rUNABLE TO CONNECT'), isNull);
      expect(ObdParser.vin('7E8 10 14 49 02 01 4D 41 54'), isNull);
    });
  });

  group('MIL and trouble codes', () {
    test('milStatus reads MIL on with 2 codes', () {
      final status = ObdParser.milStatus('7E8 06 41 01 82 07 65 04')!;
      expect(status.milOn, isTrue);
      expect(status.dtcCount, 2);
    });

    test('milStatus off', () {
      final status = ObdParser.milStatus('7E8 06 41 01 00 07 65 04')!;
      expect(status.milOn, isFalse);
      expect(status.dtcCount, 0);
    });

    test('milStatus without a reply is null', () {
      expect(ObdParser.milStatus('NO DATA'), isNull);
    });

    test('dtcs CAN single frame', () {
      expect(ObdParser.dtcs('7E8 06 43 02 01 33 01 71', service: 0x43), [
        'P0133',
        'P0171',
      ]);
    });

    test('dtcs CAN multi frame', () {
      expect(
        ObdParser.dtcs(
          '7E8 10 0A 43 04 01 33 01 71\r7E8 21 03 00 C1 23 00 00 00',
          service: 0x43,
        ),
        ['P0133', 'P0171', 'P0300', 'U0123'],
      );
    });

    test('dtcs ISO lines', () {
      expect(
        ObdParser.dtcs('48 6B 10 43 01 33 00 00 00 00 A1', service: 0x43),
        ['P0133'],
      );
    });

    test('dtcs NO DATA is empty', () {
      expect(ObdParser.dtcs('NO DATA', service: 0x43), isEmpty);
    });

    test('dtcs garbage is null', () {
      expect(ObdParser.dtcs('?', service: 0x43), isNull);
    });

    test('pending service 47', () {
      expect(ObdParser.dtcs('7E8 04 47 01 04 20', service: 0x47), ['P0420']);
    });
  });
}
