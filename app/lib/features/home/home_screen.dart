import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/health.dart';
import '../codes/codes_screen.dart';
import '../health/health_detail_screen.dart';
import 'car_map.dart';
import 'connect_sheet.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onOpenHealth});
  final VoidCallback onOpenHealth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final attention = SampleData.health
        .where((h) => h.state == HealthState.attention)
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(SampleData.carName, style: text.headlineSmall),
            ),
            const SizedBox(width: 12),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => showConnectSheet(context),
              icon: const Icon(Icons.bluetooth_rounded, size: 19),
              label: const Text('Connect'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const CarMap(health: SampleData.health),
        const SizedBox(height: 8),
        for (final h in attention) ...[
          _AlertPanel(h),
          const SizedBox(height: 12),
        ],
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final h in SampleData.health) ...[
                if (h != SampleData.health.first) const Divider(),
                _SystemRow(h),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => showConnectSheet(context),
          icon: const Icon(Icons.fiber_manual_record, size: 18),
          label: const Text('Record drive'),
        ),
        const SizedBox(height: 12),
        Panel(
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(builder: (_) => const CodesScreen()),
          ),
          child: Row(
            children: [
              const Icon(Icons.car_crash_outlined, color: AppColors.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Trouble codes', style: text.titleMedium),
                    Text(
                      '${SampleData.codes.length} found in the last check',
                      style: text.bodyMedium,
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSoft,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AlertPanel extends StatelessWidget {
  const _AlertPanel(this.health);
  final FamilyHealth health;

  @override
  Widget build(BuildContext context) {
    final alert = health.alert!;
    return Panel(
      outline: AppColors.warning,
      onTap: () => openHealthDetail(context, health),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BiText(
                  alert.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                BiText(
                  alert.what,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SystemRow extends StatelessWidget {
  const _SystemRow(this.health);
  final FamilyHealth health;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final urdu = AppScope.of(context).language == AppLanguage.urdu;
    return InkWell(
      onTap: () => openHealthDetail(context, health),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
          children: [
            Icon(
              stateIcon(health.state),
              color: stateColor(health.state),
              size: 21,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: BiText(health.family.label, style: text.titleMedium),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: urdu ? Alignment.centerLeft : Alignment.centerRight,
                child: BiText(health.summary, style: text.bodySmall),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
