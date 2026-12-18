import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../../core/app_info.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../models/vehicle.dart';
import '../../services/export/trip_exporter.dart';
import '../../services/session/drive_session.dart';
import '../cars/cars_screen.dart';
import '../setup/background_setup_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  Future<void> _exportAll(BuildContext context) async {
    final session = context.read<DriveSession>();
    final exporter = context.read<TripExporter>();
    final messenger = ScaffoldMessenger.of(context);
    if (session.vehicles.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Add a car first.')));
      return;
    }
    final car = await showDialog<Vehicle>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Export all trips of'),
        children: [
          for (final v in session.vehicles)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(v),
              child: Text(v.name),
            ),
        ],
      ),
    );
    if (car == null) return;
    try {
      final count = await exporter.shareAll(car.id);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? 'No finished trips to share.'
                : 'Shared ${plural(count, 'trip')}',
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export the trips.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    void open(Widget screen) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => screen));
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.directions_car_outlined),
            title: const Text('My cars'),
            onTap: () => open(const CarsScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.battery_charging_full),
            title: const Text('Background recording setup'),
            subtitle: const Text('Keep recording with the screen locked'),
            onTap: () => open(const BackgroundSetupScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('Export all trips'),
            subtitle: const Text('CSV files for the ML side'),
            onTap: () => _exportAll(context),
          ),
          const ListTile(
            leading: Icon(Icons.build_outlined),
            title: Text('Service log'),
            subtitle: Text('FYP-II'),
          ),
          const ListTile(
            leading: Icon(Icons.storefront_outlined),
            title: Text('Workshop'),
            subtitle: Text('FYP-II'),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About PulseDrive'),
            onTap: () => open(const AboutScreen()),
          ),
        ],
      ),
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const body = TextStyle(fontSize: 14, color: AppColors.slate, height: 1.4);
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          Text(
            'PulseDrive',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
            ),
          ),
          SizedBox(height: 4),
          Text('Context-aware car health monitoring', style: body),
          Text('Version $kAppVersion', style: body),
          SizedBox(height: 20),
          Text(
            'Final Year Project, Department of Software Engineering, Capital '
            'University of Science and Technology, Islamabad.\n\n'
            'Saad Afraz, Rubab Zulfiqar, Sehar Mujtaba\n'
            'Supervisor: Mr. Zaheer Ahmed',
            style: body,
          ),
          SizedBox(height: 20),
          Text(
            'Acknowledgement',
            style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          SizedBox(height: 6),
          Text(
            'The OBD-II Bluetooth layer and the per-vehicle baseline pipeline '
            'are adapted, with permission, from the AutoPulseAI project '
            '(github.com/Arslan30000/autoPulse-mobile).',
            style: body,
          ),
        ],
      ),
    );
  }
}
