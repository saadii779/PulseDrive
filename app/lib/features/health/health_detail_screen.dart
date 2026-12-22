import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/normal_range_bar.dart';
import '../../core/widgets/panel.dart';
import '../../models/health.dart';
import '../home/car_map.dart';
import 'health_screen.dart';
import 'trip_trend_chart.dart';

Future<void> openHealthDetail(BuildContext context, FamilyHealth health) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => HealthDetailScreen(health)),
    );

class HealthDetailScreen extends StatelessWidget {
  const HealthDetailScreen(this.health, {super.key});
  final FamilyHealth health;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final alert = health.alert;
    final range = health.range;
    final learning = health.learning;
    return Scaffold(
      appBar: AppBar(title: BiText(health.family.label)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text('Sample data, not from a car', style: text.bodySmall),
          const SizedBox(height: 14),
          BiText(alert?.title ?? health.summary, style: text.headlineSmall),
          if (alert != null) ...[
            const SizedBox(height: 8),
            BiText(alert.what, style: text.bodyMedium),
          ],
          const SizedBox(height: 18),
          if (range != null) Panel(child: NormalRangeBar(range)),
          if (learning != null) Panel(child: LearningPanel(learning)),
          if (alert != null) ...[
            const SizedBox(height: 24),
            const BiText(
              Bi('What to do', 'کیا کریں'),
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 6),
            BiText(
              alert.nextStep,
              style: text.bodyMedium!.copyWith(color: AppColors.text),
            ),
            const SizedBox(height: 24),
            Text(
              'Difference from normal, trip by trip',
              style: text.titleLarge,
            ),
            const SizedBox(height: 8),
            TripTrendChart(alert),
            const SizedBox(height: 14),
            BiText(alert.pattern, style: text.bodyMedium),
          ],
          if (health.state == HealthState.normal) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(stateIcon(health.state), color: AppColors.normal),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Nothing unusual so far. This is not a full inspection.',
                    style: text.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
          if (learning != null) ...[
            const SizedBox(height: 16),
            Text(
              'Alerts stay off until PulseDrive has seen enough healthy drives '
              'to know what is normal for this car.',
              style: text.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }
}
