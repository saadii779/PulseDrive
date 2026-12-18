import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/navigation/shell_navigation.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/recording_banner.dart';
import '../../models/obd.dart';
import '../../services/obd/obd_controller.dart';
import '../../services/session/drive_session.dart';
import '../cars/car_form_screen.dart';
import '../cars/car_picker_sheet.dart';
import '../live/widgets/device_picker_sheet.dart';

/// UI3 Vehicle Dashboard: the selected car, its connection and the running trip.
/// Health data per fault family comes with the detectors.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  static const _families = [
    _Family('Cooling system', 'E12', Icons.thermostat),
    _Family('Charging & battery', 'E13', Icons.battery_charging_full),
    _Family('Fuel mixture', 'E14', Icons.local_gas_station),
    _Family('Idle stability', 'E15', Icons.av_timer),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('PulseDrive')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const RecordingBanner(),
          const _VehicleCard(),
          const SizedBox(height: 20),
          const Text(
            'Fault families',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Monitoring starts after the healthy learning period.',
            style: TextStyle(fontSize: 13, color: AppColors.slate),
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.25,
            children: [for (final f in _families) _FamilyCard(f)],
          ),
        ],
      ),
    );
  }
}

class _VehicleCard extends StatelessWidget {
  const _VehicleCard();

  static String statusLine(ObdController obd) => switch (obd.status) {
    ObdConnectionStatus.ready =>
      'Connected · ${obd.supported.length} live parameters',
    ObdConnectionStatus.connecting ||
    ObdConnectionStatus.initializing => 'Connecting to the adapter…',
    ObdConnectionStatus.ecuAsleep => 'Adapter connected · ignition off',
    ObdConnectionStatus.reconnecting => 'Adapter lost · reconnecting…',
    ObdConnectionStatus.error => obd.error ?? 'Connection failed',
    ObdConnectionStatus.disconnected => 'Not connected',
  };

  @override
  Widget build(BuildContext context) {
    final obd = context.watch<ObdController>();
    final session = context.watch<DriveSession>();
    final car = session.selected;
    final connected =
        obd.isConnected || obd.status == ObdConnectionStatus.reconnecting;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.mint,
                  child: Icon(
                    connected
                        ? Icons.bluetooth_connected
                        : Icons.directions_car,
                    color: AppColors.teal,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        car?.name ?? 'Add your car',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      Text(
                        car == null
                            ? 'PulseDrive records each car separately.'
                            : '${car.make} ${car.model} ${car.year}\n'
                                  '${statusLine(obd)}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.slate,
                        ),
                      ),
                    ],
                  ),
                ),
                if (car != null)
                  IconButton(
                    tooltip: 'Switch car',
                    icon: const Icon(Icons.swap_horiz),
                    onPressed: () => showCarPicker(context),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (car == null)
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CarFormScreen(),
                  ),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Add car'),
              )
            else
              FilledButton.icon(
                onPressed: obd.isBusy
                    ? null
                    : () {
                        if (connected) {
                          context.read<ShellNavigation>().go(
                            ShellNavigation.live,
                          );
                        } else {
                          showDevicePicker(context);
                        }
                      },
                icon: Icon(connected ? Icons.speed : Icons.bluetooth),
                label: Text(connected ? 'Open live data' : 'Connect adapter'),
              ),
          ],
        ),
      ),
    );
  }
}

class _Family {
  const _Family(this.name, this.epic, this.icon);
  final String name;
  final String epic;
  final IconData icon;
}

class _FamilyCard extends StatelessWidget {
  const _FamilyCard(this.family);
  final _Family family;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(family.icon, color: AppColors.teal),
            const Spacer(),
            Text(
              family.name,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${family.epic} · Not learned yet',
              style: const TextStyle(fontSize: 12, color: AppColors.slate),
            ),
          ],
        ),
      ),
    );
  }
}
