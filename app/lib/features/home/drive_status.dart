import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/panel.dart';
import '../../models/obd.dart';
import 'connect_sheet.dart';

/// Short words for the button at the top of Home.
String linkLabel(ObdConnectionStatus status) => switch (status) {
  ObdConnectionStatus.disconnected || ObdConnectionStatus.error => 'Connect',
  ObdConnectionStatus.connecting ||
  ObdConnectionStatus.initializing => 'Connecting',
  ObdConnectionStatus.reconnecting => 'Reconnecting',
  ObdConnectionStatus.ready || ObdConnectionStatus.ecuAsleep => 'Connected',
};

/// What is happening with this car now, and the one thing to do about it.
class DriveStatus extends StatelessWidget {
  const DriveStatus({super.key});

  (String, String) _words(AppServices services) {
    final obd = services.obd;
    final trip = services.recorder.current;
    if (services.recorder.lastError != null) {
      return ('Readings are not being saved', services.recorder.lastError!);
    }
    if (trip != null) {
      final minutes = DateTime.now().difference(trip.startedAt).inMinutes;
      return obd.status == ObdConnectionStatus.reconnecting
          ? (
              'Adapter lost, trying again',
              'The drive so far is saved. Check that the adapter is plugged in.',
            )
          : (
              'Recording this drive',
              '${minutes < 1 ? 'Less than a minute' : '$minutes min'} so far. '
                  'You can lock the phone.',
            );
    }
    return switch (obd.status) {
      ObdConnectionStatus.disconnected => (
        'Ready for a drive',
        'Connect the adapter and PulseDrive records the drive by itself.',
      ),
      ObdConnectionStatus.connecting || ObdConnectionStatus.initializing => (
        'Connecting',
        'Talking to ${obd.device?.name ?? 'the adapter'}.',
      ),
      ObdConnectionStatus.ready => (
        'Connected',
        'Recording starts when the engine runs.',
      ),
      ObdConnectionStatus.ecuAsleep => (
        'Ignition is off',
        'Turn the key on. Recording starts when the engine runs.',
      ),
      ObdConnectionStatus.reconnecting => (
        'Adapter lost, trying again',
        'Check that it is plugged in and lit.',
      ),
      ObdConnectionStatus.error => (
        'Could not connect',
        obd.error ?? 'Check the adapter and try again.',
      ),
    };
  }

  Future<void> _stop(BuildContext context, AppServices services) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop recording?'),
        content: const Text(
          'The drive so far is saved. A new recording starts the next time the '
          'engine starts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep recording'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (yes == true) unawaited(services.recorder.stop());
  }

  @override
  Widget build(BuildContext context) {
    final services = ServicesScope.of(context);
    final text = Theme.of(context).textTheme;
    final recording = services.recorder.current != null;
    return ListenableBuilder(
      listenable: services.obd,
      builder: (context, _) {
        final (title, body) = _words(services);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, textAlign: TextAlign.center, style: text.headlineSmall),
            const SizedBox(height: 8),
            Text(body, textAlign: TextAlign.center, style: text.bodyMedium),
            const SizedBox(height: 16),
            if (services.session.vinConflict != null) ...[
              _VinPanel(services),
              const SizedBox(height: 12),
            ],
            PressScale(
              child: FilledButton.icon(
                style: recording
                    ? FilledButton.styleFrom(
                        backgroundColor: AppColors.warningText,
                      )
                    : null,
                onPressed: () => recording
                    ? _stop(context, services)
                    : showConnectSheet(context),
                icon: Icon(
                  recording
                      ? Icons.stop_rounded
                      : services.obd.isConnected
                      ? Icons.tune_rounded
                      : Icons.fiber_manual_record,
                  size: 18,
                ),
                label: Text(
                  recording
                      ? 'Stop recording'
                      : services.obd.isConnected
                      ? 'Connection details'
                      : 'Record drive',
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The connected car says it is not the selected one. Nothing is recorded
/// until someone answers, because it would teach the wrong car.
class _VinPanel extends StatelessWidget {
  const _VinPanel(this.services);
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final session = services.session;
    final other = session.vinConflict!.matching;
    return Panel(
      outline: AppColors.warning,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            other == null
                ? 'This does not look like ${session.selected?.name}'
                : 'This looks like ${other.name}',
            style: text.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Its chassis number is different. Nothing is recorded until you '
            'choose.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 10),
          if (other != null)
            FilledButton(
              onPressed: () =>
                  session.resolveVinConflict(switchToMatching: true),
              child: Text('Use ${other.name}'),
            ),
          TextButton(
            onPressed: () =>
                session.resolveVinConflict(switchToMatching: false),
            child: Text('It is ${session.selected?.name}, record anyway'),
          ),
        ],
      ),
    );
  }
}
