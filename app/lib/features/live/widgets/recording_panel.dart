import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/recording_banner.dart';
import '../../../models/trip.dart';
import '../../../services/obd/obd_controller.dart';
import '../../../services/recording/trip_recorder.dart';

/// The running trip: elapsed time, the AC toggle and Stop. Large buttons, because
/// the driver may tap them in the car (before moving, or a passenger).
class RecordingPanel extends StatelessWidget {
  const RecordingPanel({super.key});

  Future<void> _confirmStop(BuildContext context, TripRecorder recorder) async {
    final stop = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Stop this trip?'),
        content: const Text(
          'A new trip starts on its own only after the engine has been '
          'switched off once.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep recording'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Stop trip'),
          ),
        ],
      ),
    );
    if (stop == true) await recorder.stop();
  }

  @override
  Widget build(BuildContext context) {
    final recorder = context.watch<TripRecorder>();
    context.watch<ObdController>(); // refreshes the clock every second
    final trip = recorder.current;
    if (trip == null) return const SizedBox.shrink();
    final elapsed = DateTime.now().difference(trip.startedAt);
    Widget acButton(String label, bool on) {
      final selected = recorder.acState == (on ? AcState.on : AcState.off);
      final style = ButtonStyle(
        minimumSize: WidgetStateProperty.all(const Size.fromHeight(56)),
        textStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      );
      void tap() => recorder.setAc(on);
      return Expanded(
        child: selected
            ? FilledButton(onPressed: tap, style: style, child: Text(label))
            : OutlinedButton(onPressed: tap, style: style, child: Text(label)),
      );
    }

    return Card(
      color: AppColors.panel,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.fiber_manual_record, color: AppColors.red),
                const SizedBox(width: 8),
                Text(
                  'Recording · ${elapsedText(elapsed)}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              acText(recorder.acState),
              style: TextStyle(
                color: recorder.acState == AcState.unknown
                    ? AppColors.amberDark
                    : AppColors.slate,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (recorder.lastError != null) ...[
              const SizedBox(height: 4),
              Text(
                recorder.lastError!,
                style: const TextStyle(
                  color: AppColors.red,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                acButton('AC ON', true),
                const SizedBox(width: 12),
                acButton('AC OFF', false),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _confirmStop(context, recorder),
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Stop trip'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
