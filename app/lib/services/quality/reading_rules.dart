import 'package:flutter/foundation.dart';

import '../../models/obd.dart';

/// Values a working sensor cannot produce. Marked readings are shown in the app
/// and left out of training. The same table lives in ml/reading_rules.json; a test
/// fails if the two differ.
///
/// Fuel trims and MAP have no rule on purpose: an extreme trim is real fault
/// evidence, not a sensor error.
@immutable
class ReadingRule {
  final double? min;
  final double? max;

  /// Exact raw defaults an open or shorted sensor reports (0x00 → −40 °C,
  /// 0xFF → 215 °C).
  final List<double> sentinels;

  /// An isolated spike: both the step in and the step out exceed this rate, in
  /// opposite directions.
  final double? maxStepPerS;

  /// For coded values (fuel system status), the only legal codes.
  final List<double>? allowed;

  const ReadingRule({
    this.min,
    this.max,
    this.sentinels = const [],
    this.maxStepPerS,
    this.allowed,
  });

  factory ReadingRule.fromJson(Map<String, dynamic> json) {
    double? n(String key) => (json[key] as num?)?.toDouble();
    List<double>? list(String key) =>
        (json[key] as List?)?.map((v) => (v as num).toDouble()).toList();
    return ReadingRule(
      min: n('min'),
      max: n('max'),
      sentinels: list('sentinels') ?? const [],
      maxStepPerS: n('max_step_per_s'),
      allowed: list('allowed'),
    );
  }

  /// True when no working sensor could report [value].
  bool rejects(double value) =>
      sentinels.contains(value) ||
      (min != null && value < min!) ||
      (max != null && value > max!) ||
      (allowed != null && !allowed!.contains(value));

  @override
  bool operator ==(Object other) =>
      other is ReadingRule &&
      other.min == min &&
      other.max == max &&
      listEquals(other.sentinels, sentinels) &&
      other.maxStepPerS == maxStepPerS &&
      listEquals(other.allowed, allowed);

  @override
  int get hashCode => Object.hash(
    min,
    max,
    Object.hashAll(sentinels),
    maxStepPerS,
    allowed == null ? null : Object.hashAll(allowed!),
  );

  @override
  String toString() =>
      'ReadingRule(min: $min, max: $max, sentinels: $sentinels, '
      'maxStepPerS: $maxStepPerS, allowed: $allowed)';
}

const _percent = ReadingRule(min: 0, max: 100);
const _temperature = ReadingRule(min: -40, max: 150, sentinels: [-40, 215]);
const _voltage = ReadingRule(min: 6, max: 18);

const readingRules = <ObdParameter, ReadingRule>{
  ObdParameter.rpm: ReadingRule(min: 0, max: 10000, maxStepPerS: 10000),
  ObdParameter.speed: ReadingRule(min: 0, max: 250, maxStepPerS: 40),
  ObdParameter.load: _percent,
  ObdParameter.throttle: _percent,
  ObdParameter.relativeThrottle: _percent,
  ObdParameter.commandedThrottle: _percent,
  ObdParameter.fuelLevel: _percent,
  ObdParameter.coolant: _temperature,
  ObdParameter.intake: _temperature,
  ObdParameter.ambient: _temperature,
  ObdParameter.maf: ReadingRule(min: 0, max: 300),
  ObdParameter.batteryVoltage: _voltage,
  ObdParameter.moduleVoltage: _voltage,
  ObdParameter.fuelSystem: ReadingRule(allowed: [0, 1, 2, 4, 8, 16]),
};
