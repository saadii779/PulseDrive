import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/trip.dart';
import '../../services/obd/obd_controller.dart';
import '../../services/recording/trip_recorder.dart';
import '../navigation/shell_navigation.dart';
import '../theme/app_colors.dart';

/// "12:34" for a running trip.
String elapsedText(Duration d) {
  final total = d.isNegative ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

String acText(AcState state) => switch (state) {
  AcState.unknown => 'AC: not set',
  AcState.on => 'AC: on',
  AcState.off => 'AC: off',
};

/// Shown on Home while a trip records. Tapping it opens the Live tab.
class RecordingBanner extends StatelessWidget {
  const RecordingBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final recorder = context.watch<TripRecorder>();
    context.watch<ObdController>(); // ticks every second while connected
    final trip = recorder.current;
    if (trip == null) return const SizedBox.shrink();
    final elapsed = DateTime.now().difference(trip.startedAt);
    return Card(
      color: AppColors.teal,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.read<ShellNavigation>().go(ShellNavigation.live),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(
                Icons.fiber_manual_record,
                color: AppColors.white,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Recording · ${elapsedText(elapsed)}',
                      style: const TextStyle(
                        color: AppColors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      acText(recorder.acState),
                      style: const TextStyle(color: AppColors.mint),
                    ),
                    if (recorder.lastError != null)
                      Text(
                        recorder.lastError!,
                        style: const TextStyle(
                          color: AppColors.amber,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.white),
            ],
          ),
        ),
      ),
    );
  }
}
