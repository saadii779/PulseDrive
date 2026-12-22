import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/features/live/real_live.dart';
import 'package:pulsedrive/models/obd.dart';

void main() {
  final now = DateTime(2026, 12, 22, 12);

  LiveReading read({
    double? value = 90,
    ObdSampleStatus status = ObdSampleStatus.valid,
    int age = 1,
    bool connected = true,
    bool hasSample = true,
    Set<ObdParameter> supported = const {ObdParameter.coolant},
  }) {
    final at = now.subtract(Duration(seconds: age));
    return LiveReading.of(
      ObdParameter.coolant,
      connected: connected,
      supported: supported,
      now: now,
      sample: hasSample
          ? ObdSample(
              parameter: ObdParameter.coolant,
              value: value,
              status: status,
              requestedAt: at,
              receivedAt: at,
              latencyMs: 50,
            )
          : null,
    );
  }

  test('a fresh reading is shown without a note', () {
    expect(read().value, 90);
    expect(read().note, isNull);
  });

  test('E1-US3: a reading older than 5 seconds says how old it is', () {
    expect(read(age: 5).stale, isFalse);
    expect(read(age: 6).stale, isTrue);
    expect(read(age: 6).note, '6 s old');
  });

  test('nothing is invented when there is no usable reading', () {
    expect(read(connected: false).value, isNull);
    expect(read(hasSample: false).note, 'Waiting');
    expect(read(status: ObdSampleStatus.noData, value: null).value, isNull);
    expect(
      read(supported: const {ObdParameter.rpm}).note,
      'Not given by this car',
    );
    // -40 is what a broken coolant sensor answers.
    expect(read(value: -40).note, 'Sensor error');
  });
}
