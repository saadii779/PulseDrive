import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../services/session/drive_session.dart';

/// Recording waits here: the car's VIN says it is not the selected car.
class VinConflictCard extends StatelessWidget {
  const VinConflictCard({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<DriveSession>();
    final conflict = session.vinConflict;
    final selected = session.selected;
    if (conflict == null || selected == null) return const SizedBox.shrink();
    final matching = conflict.matching;
    return Card(
      color: const Color(0xFFFFF4E5),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: AppColors.amberDark),
                SizedBox(width: 8),
                Text(
                  'Recording paused',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              matching != null
                  ? 'This looks like ${matching.name}. Switch?'
                  : "This car's VIN doesn't match ${selected.name}.",
            ),
            const SizedBox(height: 4),
            Text(
              'VIN ${conflict.vin}',
              style: const TextStyle(fontSize: 12, color: AppColors.slate),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: matching != null
                  ? [
                      FilledButton(
                        onPressed: () =>
                            session.resolveVinConflict(switchToMatching: true),
                        child: const Text('Switch'),
                      ),
                      OutlinedButton(
                        onPressed: () =>
                            session.resolveVinConflict(switchToMatching: false),
                        child: Text('Record as ${selected.name}'),
                      ),
                    ]
                  : [
                      FilledButton(
                        onPressed: () =>
                            session.resolveVinConflict(switchToMatching: false),
                        child: const Text('Record anyway'),
                      ),
                      OutlinedButton(
                        onPressed: session.disconnect,
                        child: const Text('Disconnect'),
                      ),
                    ],
            ),
          ],
        ),
      ),
    );
  }
}
