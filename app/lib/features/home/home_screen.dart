import 'package:flutter/material.dart';

import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/health.dart';
import '../codes/codes_screen.dart';
import '../health/health_detail_screen.dart';
import 'connect_sheet.dart';
import 'drive_status.dart';
import 'health_ring.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.arrive = true});

  /// The car drives in only when the app opens, not on every visit to the tab.
  final bool arrive;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final services = ServicesScope.of(context);
    final sample = showsSample(context);
    final car = services.session.selected;
    final attention = SampleData.health
        .where((h) => h.state == HealthState.attention)
        .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        // Large text moves the button to its own line.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Text(
              sample ? SampleData.carName : car!.name,
              style: text.headlineSmall,
            ),
            PressScale(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  backgroundColor: AppColors.text,
                ),
                onPressed: () => showConnectSheet(context),
                icon: const Icon(Icons.bluetooth_rounded, size: 19),
                label: Text(
                  sample ? 'Connect' : linkLabel(services.obd.status),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        HealthRing(
          // A new ring for a new car, so it fills again from the start.
          key: ValueKey(sample ? null : car!.id),
          health: sample ? SampleData.health : FamilyHealth.unchecked,
          arrive: arrive,
          civic: sample || car!.model.toLowerCase().contains('civic'),
        ),
        const SizedBox(height: 22),
        if (sample) ...[
          for (final h in attention) _AlertText(h),
          const SizedBox(height: 16),
          PressScale(
            child: FilledButton.icon(
              onPressed: () => showConnectSheet(context),
              icon: const Icon(Icons.fiber_manual_record, size: 18),
              label: const Text('Record drive'),
            ),
          ),
        ] else
          const DriveStatus(),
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
                      sample
                          ? '${SampleData.codes.length} found in the last check'
                          : 'Read at the start of every drive',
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

/// The alert in plain words, straight under the ring that points at it.
class _AlertText extends StatelessWidget {
  const _AlertText(this.health);
  final FamilyHealth health;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final alert = health.alert!;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => openHealthDetail(context, health),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          children: [
            BiText(alert.title, center: true, style: text.headlineSmall),
            const SizedBox(height: 8),
            BiText(alert.what, center: true, style: text.bodyMedium),
            const SizedBox(height: 10),
            BiText(
              const Bi('See what to do', 'دیکھیں کیا کرنا ہے'),
              center: true,
              style: text.titleMedium!.copyWith(color: AppColors.warningText),
            ),
          ],
        ),
      ),
    );
  }
}
