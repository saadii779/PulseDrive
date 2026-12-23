import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../models/health.dart';
import '../auth/auth_gate.dart';
import '../auth/auth_widgets.dart';
import '../cars/cars_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final state = AppScope.of(context);
    final services = ServicesScope.of(context);
    final car = services.session.selected;
    final learning = services.learning;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Text('Profile', style: text.headlineSmall),
        const SizedBox(height: 14),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Language of the health texts', style: text.titleMedium),
              const SizedBox(height: 12),
              SegmentedButton<AppLanguage>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: AppLanguage.english,
                    label: Text('English'),
                  ),
                  ButtonSegment(value: AppLanguage.urdu, label: Text('اردو')),
                ],
                selected: {state.language},
                onSelectionChanged: (s) => state.language = s.first,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _row(
                context,
                Icons.directions_car_outlined,
                'My cars',
                car?.name ?? 'Add your car',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const CarsScreen()),
                ),
              ),
              const Divider(),
              const _AccountRow(),
              const Divider(),
              _row(
                context,
                Icons.cloud_outlined,
                'Cloud backup',
                'Not built yet. Trips stay on this phone.',
              ),
            ],
          ),
        ),
        if (car != null) ...[
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: learning,
            builder: (context, _) => Panel(
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                title: Text('Outside temperature', style: text.titleMedium),
                subtitle: Text(
                  'Look it up on open-meteo.com when the car does not report it. '
                  'Sends the date and rough area of a drive, nothing else.',
                  style: text.bodyMedium,
                ),
                value: learning.weatherAllowed ?? false,
                onChanged: learning.allowWeather,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            padding: EdgeInsets.zero,
            child: SwitchListTile(
              title: Text('Show sample data', style: text.titleMedium),
              subtitle: Text(
                'For showing the finished look. Your own trips are kept.',
                style: text.bodyMedium,
              ),
              value: showsSample(context),
              onChanged: (on) => state.sample = on ? true : null,
            ),
          ),
        ],
        const SizedBox(height: 12),
        Panel(
          onTap: () =>
              showLicensePage(context: context, applicationName: 'PulseDrive'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('About PulseDrive', style: text.titleMedium),
              const SizedBox(height: 6),
              Text(
                'Final year project, BS Software Engineering, CUST Islamabad. '
                'Saad Afraz, Rubab Zulfiqar and Sehar Mujtaba. Supervisor: '
                'Mr. Zaheer Ahmed.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 10),
              Text(
                'Parts of this app are adapted from AutoPulseAI by Muhammad '
                'Arslan and his team (github.com/Arslan30000/autoPulse-mobile).',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 10),
              Text(
                'Car photo: "Honda CIVIC SEDAN (FC1)" by '
                'Tokumeigakarinoaoshima, Wikimedia Commons, CC BY-SA 4.0. '
                'Background removed.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 10),
              Text(
                'Tap for licences',
                style: text.bodySmall!.copyWith(color: AppColors.primary),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    IconData icon,
    String title,
    String sub, {
    VoidCallback? onTap,
  }) {
    final text = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium),
                  Text(sub, style: text.bodyMedium),
                ],
              ),
            ),
            if (onTap != null)
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSoft,
              ),
          ],
        ),
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow();

  Future<void> _logOut(BuildContext context) async {
    final auth = AuthScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You need internet to log in again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay logged in'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    final failure = await runAuthStep(auth.signOut);
    if (failure != null) {
      messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final auth = AuthScope.of(context);
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          const Icon(Icons.account_circle_outlined, color: AppColors.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Account', style: text.titleMedium),
                Text(
                  auth.user?.email ?? 'Not set up in this build',
                  style: text.bodyMedium,
                ),
              ],
            ),
          ),
          if (auth.user != null)
            TextButton(
              onPressed: () => _logOut(context),
              child: const Text('Log out'),
            ),
        ],
      ),
    );
  }
}
