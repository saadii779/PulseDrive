import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../services/background/background_service.dart';
import '../../services/location/location_provider.dart';

/// Lets the phone keep recording with the screen locked. Every item is optional.
class BackgroundSetupScreen extends StatefulWidget {
  const BackgroundSetupScreen({super.key});

  @override
  State<BackgroundSetupScreen> createState() => _BackgroundSetupScreenState();
}

class _BackgroundSetupScreenState extends State<BackgroundSetupScreen>
    with WidgetsBindingObserver {
  bool? _notifications;
  bool? _battery;
  bool? _location;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The battery setting is changed in Android's own screen.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final service = context.read<BackgroundService>();
    final location = context.read<LocationProvider>();
    final results = await Future.wait([
      service.notificationsAllowed(),
      service.batteryUnrestricted(),
      location.hasPermission(),
    ]);
    if (!mounted) return;
    setState(() {
      _notifications = results[0];
      _battery = results[1];
      _location = results[2];
    });
  }

  @override
  Widget build(BuildContext context) {
    final service = context.read<BackgroundService>();
    final location = context.read<LocationProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Background recording')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Trips record with the screen locked. These settings help Android '
            'leave PulseDrive running while you drive.',
            style: TextStyle(color: AppColors.slate),
          ),
          const SizedBox(height: 16),
          _SetupRow(
            icon: Icons.notifications_outlined,
            title: 'Notifications',
            detail: 'Shows "Recording trip" while connected.',
            done: _notifications,
            action: 'Allow',
            onPressed: () async {
              await service.requestNotifications();
              await _refresh();
            },
          ),
          _SetupRow(
            icon: Icons.battery_charging_full,
            title: 'Background battery use',
            detail: 'Stops Android from pausing the app during a drive.',
            done: _battery,
            action: 'Allow',
            onPressed: () async {
              await service.requestBatteryUnrestricted();
              await _refresh();
            },
          ),
          _SetupRow(
            icon: Icons.location_on_outlined,
            title: 'Location for weather',
            detail:
                'One rough location per trip, to look up the outside '
                'temperature. No route is recorded.',
            done: _location,
            action: 'Allow',
            onPressed: () async {
              await location.requestPermission();
              await _refresh();
            },
          ),
          const SizedBox(height: 12),
          const Card(
            color: AppColors.panel,
            child: Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'Xiaomi, Oppo, Vivo, Infinix and Tecno phones close apps in the '
                'background. Open Settings → Apps → PulseDrive → Battery → '
                'No restrictions, and allow Autostart.',
                style: TextStyle(height: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

class _SetupRow extends StatelessWidget {
  const _SetupRow({
    required this.icon,
    required this.title,
    required this.detail,
    required this.done,
    required this.action,
    required this.onPressed,
  });

  final IconData icon;
  final String title;
  final String detail;
  final bool? done;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(icon, color: AppColors.teal),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    detail,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.slate,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (done == true)
              const Chip(label: Text('Allowed'))
            else
              OutlinedButton(
                onPressed: done == null ? null : onPressed,
                child: Text(action),
              ),
          ],
        ),
      ),
    );
  }
}
