import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/normal_range_bar.dart';
import '../../core/widgets/panel.dart';
import '../../core/theme/app_colors.dart';
import '../../data/sample_data.dart';
import '../../models/health.dart';
import '../home/car_map.dart';
import 'health_detail_screen.dart';

class HealthScreen extends StatelessWidget {
  const HealthScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Text('Health', style: text.headlineSmall),
        const SizedBox(height: 4),
        Text(
          'Compared with how this car normally behaves in the same heat, '
          'AC use and traffic.',
          style: text.bodyMedium,
        ),
        const SizedBox(height: 16),
        for (final h in SampleData.health) ...[
          _FamilyPanel(h),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}

class _FamilyPanel extends StatelessWidget {
  const _FamilyPanel(this.health);
  final FamilyHealth health;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = stateColor(health.state);
    final range = health.range;
    final learning = health.learning;
    return Panel(
      outline: health.state == HealthState.attention
          ? AppColors.warning
          : AppColors.border,
      onTap: () => openHealthDetail(context, health),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(health.family.icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BiText(health.family.label, style: text.titleMedium),
                    BiText(
                      health.summary,
                      style: text.bodySmall!.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (range != null) NormalRangeBar(range),
          if (learning != null) LearningPanel(learning),
        ],
      ),
    );
  }
}

/// Learning is shown by coverage, so the owner knows what to drive next.
class LearningPanel extends StatelessWidget {
  const LearningPanel(this.learning, {super.key});
  final LearningProgress learning;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final urdu = AppScope.of(context).language == AppLanguage.urdu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: learning.fraction,
            minHeight: 6,
            color: AppColors.primary,
            backgroundColor: AppColors.surfaceDeep,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${learning.days} of ${LearningProgress.daysNeeded} days and '
          '${learning.minutes} of ${LearningProgress.minutesNeeded} minutes '
          'recorded',
          style: text.bodySmall,
        ),
        BiText(
          Bi(
            'Still needs ${learning.missing.en}',
            'ابھی ضرورت ہے: ${learning.missing.ur}',
          ),
          style: text.bodySmall!.copyWith(
            color: AppColors.text,
            height: urdu ? 1.75 : null,
          ),
        ),
      ],
    );
  }
}
