import 'package:flutter/material.dart';

import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/sample_trip.dart';
import 'recorded_codes.dart';

class CodesScreen extends StatelessWidget {
  const CodesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sample = showsSample(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Trouble codes')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          if (sample) ...[
            Text('Sample data, not from a car', style: text.bodySmall),
            const SizedBox(height: 14),
          ] else
            const RecordedCodes(),
          for (final code
              in sample ? SampleData.codes : const <TroubleCode>[]) ...[
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(code.code, style: text.headlineSmall),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          code.pending
                              ? 'Pending, not confirmed yet'
                              : 'Stored by the car',
                          style: text.bodySmall!.copyWith(
                            color: AppColors.warningText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  BiText(code.meaning, style: text.titleMedium),
                  const SizedBox(height: 6),
                  BiText(code.advice, style: text.bodyMedium),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_outline_rounded, color: AppColors.textSoft),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'PulseDrive only reads codes. It never clears them, so a '
                  'fault is never hidden from you or your mechanic.',
                  style: text.bodyMedium,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
