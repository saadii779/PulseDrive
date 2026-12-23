import 'package:flutter/material.dart';

import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/gauge.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/health.dart';
import '../../models/trip.dart';
import 'real_live.dart';

class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      showsSample(context) ? const _SampleLive() : const RealLive();
}

class _SampleLive extends StatelessWidget {
  const _SampleLive();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final range = SampleData.of(FaultFamily.cooling).range!;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Text('Live', style: text.headlineSmall),
        const SizedBox(height: 14),
        const _Conditions(),
        const SizedBox(height: 14),
        Panel(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 230),
              child: const Gauge(
                label: 'Speed',
                unit: 'km/h',
                value: SampleData.speed,
                maximum: 240,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(
              child: Panel(
                padding: EdgeInsets.all(12),
                child: Gauge(
                  label: 'RPM',
                  unit: 'rpm',
                  value: SampleData.rpm,
                  maximum: 8000,
                  divisions: 8,
                  tickDivisor: 1000,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Panel(
                padding: const EdgeInsets.all(12),
                child: Gauge(
                  label: 'Coolant',
                  unit: '°C',
                  value: SampleData.coolant,
                  maximum: 140,
                  divisions: 7,
                  normal: (range.low, range.high),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Container(
              width: 18,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.normal,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Green is normal for this car in these conditions',
                style: text.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Text('Other readings', style: text.titleLarge),
        const SizedBox(height: 6),
        for (final (name, value, unit) in SampleData.otherReadings) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(child: Text(name, style: text.bodyMedium)),
                Text(
                  '$value $unit',
                  style: text.titleMedium!.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
        ],
      ],
    );
  }
}

/// What the readings are judged against: driving state, outside heat and AC.
class _Conditions extends StatefulWidget {
  const _Conditions();

  @override
  State<_Conditions> createState() => _ConditionsState();
}

class _ConditionsState extends State<_Conditions> {
  AcState _ac = AcState.unknown;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final outside = SampleData.context.outsideC;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.traffic_rounded, color: AppColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BiText(SampleData.context.state, style: text.titleMedium),
                    Text(
                      outside == null
                          ? 'Outside temperature missing'
                          : '${outside.round()} °C outside',
                      style: text.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                _ac == AcState.unknown ? 'Is the AC on?' : 'AC',
                style: text.bodyMedium!.copyWith(color: AppColors.text),
              ),
              SegmentedButton<AcState>(
                showSelectedIcon: false,
                emptySelectionAllowed: true,
                segments: const [
                  ButtonSegment(value: AcState.off, label: Text('Off')),
                  ButtonSegment(value: AcState.on, label: Text('On')),
                ],
                selected: {if (_ac != AcState.unknown) _ac},
                onSelectionChanged: (s) =>
                    setState(() => _ac = s.firstOrNull ?? _ac),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
