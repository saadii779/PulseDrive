import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/obd.dart';
import '../../services/obd/obd_controller.dart';
import '../../services/recording/trip_recorder.dart';
import '../../services/session/drive_session.dart';
import 'widgets/device_picker_sheet.dart';
import 'widgets/driving_state_card.dart';
import 'widgets/recording_panel.dart';
import 'widgets/vin_conflict_card.dart';
import 'widgets/live_tile.dart';

/// UI4 Live OBD Data (E1-US1, US3, US5).
class LiveScreen extends StatelessWidget {
  const LiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final obd = context.watch<ObdController>();
    final session = context.watch<DriveSession>();
    final recording = context.watch<TripRecorder>().isRecording;
    final status = switch (obd.status) {
      ObdConnectionStatus.ready => _LiveData(obd),
      ObdConnectionStatus.ecuAsleep => _StatusNote(
        icon: Icons.power_settings_new,
        title: 'Adapter connected · ignition off',
        message: _voltageLine(obd),
      ),
      ObdConnectionStatus.reconnecting => const _StatusNote(
        icon: Icons.sync_problem,
        title: 'Adapter lost · reconnecting…',
        message: 'The trip continues when the adapter answers again.',
      ),
      ObdConnectionStatus.connecting ||
      ObdConnectionStatus.initializing => _Connecting(obd),
      _ => _NotConnected(obd),
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('Live data'),
        actions: [
          if (obd.isConnected || obd.status == ObdConnectionStatus.reconnecting)
            IconButton(
              tooltip: 'Disconnect',
              icon: const Icon(Icons.link_off),
              onPressed: session.disconnect,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (session.vinConflict != null) ...[
            const VinConflictCard(),
            const SizedBox(height: 12),
          ],
          if (session.backgroundUnavailable && obd.isConnected) ...[
            const Card(
              color: Color(0xFFFFF4E5),
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'Android did not allow background recording. Keep '
                  'PulseDrive open, or check More → Background recording setup.',
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (recording) ...[
            const RecordingPanel(),
            const SizedBox(height: 12),
          ],
          if (obd.isConnected) ...[
            const DrivingStateCard(),
            const SizedBox(height: 12),
          ],
          status,
        ],
      ),
    );
  }
}

String _voltageLine(ObdController obd) {
  final volts = obd.samples[ObdParameter.batteryVoltage]?.value;
  final base = volts == null
      ? 'Reading battery voltage…'
      : 'Battery ${volts.toStringAsFixed(2)} V';
  return obd.restingVoltage == null ? base : '$base · Resting voltage saved';
}

class _StatusNote extends StatelessWidget {
  const _StatusNote({
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24),
    child: EmptyState(icon: icon, title: title, message: message),
  );
}

class _NotConnected extends StatelessWidget {
  const _NotConnected(this.obd);
  final ObdController obd;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        const EmptyState(
          icon: Icons.bluetooth_searching,
          title: 'No adapter connected',
          message:
              'Connect the OBD-II adapter to see RPM, speed, coolant '
              'temperature, fuel trims and battery voltage live.',
        ),
        if (obd.error != null)
          Card(
            color: const Color(0xFFFFF4E5),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, color: AppColors.amberDark),
                  const SizedBox(width: 10),
                  Expanded(child: Text(obd.error!)),
                ],
              ),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => showDevicePicker(context),
          icon: const Icon(Icons.bluetooth),
          label: const Text('Choose adapter'),
        ),
      ],
    );
  }
}

class _Connecting extends StatelessWidget {
  const _Connecting(this.obd);
  final ObdController obd;

  @override
  Widget build(BuildContext context) {
    final step = obd.status == ObdConnectionStatus.connecting
        ? 'Opening Bluetooth connection…'
        : 'Starting the adapter and finding the car\'s protocol…';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 20),
            Text(
              obd.device?.name ?? '',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(step, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            const Text(
              'The first connection can take up to 15 seconds.',
              style: TextStyle(fontSize: 12, color: AppColors.slate),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: context.read<DriveSession>().disconnect,
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveData extends StatelessWidget {
  const _LiveData(this.obd);
  final ObdController obd;

  @override
  Widget build(BuildContext context) {
    final readable = ObdParameter.values.where(obd.supported.contains).toList();
    final missing = ObdParameter.values
        .where((p) => !obd.supported.contains(p))
        .map((p) => p.label)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ConnectionCard(obd),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.7,
          children: [
            for (final p in readable)
              LiveTile(parameter: p, sample: obd.samples[p]),
          ],
        ),
        if (missing.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'Not reported by this car: ${missing.join(', ')}.',
            style: const TextStyle(fontSize: 12, color: AppColors.slate),
          ),
        ],
      ],
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard(this.obd);
  final ObdController obd;

  @override
  Widget build(BuildContext context) {
    TextSpan row(String k, String? v) => TextSpan(
      children: [
        TextSpan(
          text: '$k  ',
          style: const TextStyle(color: AppColors.slate),
        ),
        TextSpan(
          text: '${v ?? '-'}\n',
          style: const TextStyle(color: AppColors.ink),
        ),
      ],
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.bluetooth_connected, color: AppColors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    obd.device?.name ?? 'Adapter',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 13, height: 1.5),
                children: [
                  row('Protocol', obd.protocol),
                  row('Adapter', obd.adapterIdentity),
                  row('ECU', obd.ecuSource),
                  row('Supported PIDs', '${obd.supportedPids.length}'),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: obd.carReport()));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Car report copied. Paste it in the team chat.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy car report'),
            ),
          ],
        ),
      ),
    );
  }
}
