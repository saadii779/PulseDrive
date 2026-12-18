import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/navigation/shell_navigation.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/obd.dart';
import '../../../services/obd/obd_controller.dart';
import '../../../services/session/drive_session.dart';
import '../../cars/car_form_screen.dart';

/// Lists the adapters paired in Android's Bluetooth settings (E1-US1).
/// Without a selected car, asks for one first: every trip needs its car.
Future<void> showDevicePicker(BuildContext context) {
  final obd = context.read<ObdController>();
  final session = context.read<DriveSession>();
  final nav = context.read<ShellNavigation>();
  if (session.selected == null) {
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const CarFormScreen()));
  }
  obd.loadDevices();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => ChangeNotifierProvider.value(
      value: obd,
      child: _DevicePicker(
        onSelected: (device) {
          Navigator.of(sheetContext).pop();
          nav.go(ShellNavigation.live);
          session.connect(device);
        },
      ),
    ),
  );
}

class _DevicePicker extends StatelessWidget {
  const _DevicePicker({required this.onSelected});
  final void Function(ObdDevice device) onSelected;

  @override
  Widget build(BuildContext context) {
    final obd = context.watch<ObdController>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Choose your OBD-II adapter',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Plug the adapter in, turn the ignition on, and pair it once in '
              'Android Bluetooth settings (PIN is usually 1234 or 0000).',
              style: TextStyle(fontSize: 13, color: AppColors.slate),
            ),
            const SizedBox(height: 12),
            if (obd.loadingDevices)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (obd.error != null)
              _Message(obd.error!, error: true)
            else if (obd.devices.isEmpty)
              const _Message('No paired Bluetooth Classic devices found.')
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final device in obd.devices)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.bluetooth,
                          color: AppColors.teal,
                        ),
                        title: Text(device.name),
                        subtitle: Text(device.address),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => onSelected(device),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: obd.openSettings,
                    icon: const Icon(Icons.settings_bluetooth),
                    label: const Text('Bluetooth settings'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: obd.loadingDevices ? null : obd.loadDevices,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text, {this.error = false});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        text,
        style: TextStyle(color: error ? AppColors.red : AppColors.slate),
      ),
    );
  }
}
