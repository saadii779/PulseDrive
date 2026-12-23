import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/services_scope.dart';
import '../../core/widgets/motion.dart';
import '../../models/obd.dart';
import '../health/health_screen.dart';
import '../home/home_screen.dart';
import '../live/live_screen.dart';
import '../profile/profile_screen.dart';
import '../trips/trips_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  bool _forward = true;
  bool _leftHome = false;

  void _go(int tab) {
    if (tab == _tab) return;
    HapticFeedback.selectionClick();
    setState(() {
      _forward = tab > _tab;
      _leftHome = true;
      _tab = tab;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    // Android's back button returns to Home before it leaves the app.
    canPop: _tab == 0,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _go(0);
    },
    child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const _SampleNotice(),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: ScreenSwitcher(
                  forward: _forward,
                  child: switch (_tab) {
                    0 => HomeScreen(arrive: !_leftHome),
                    1 => const LiveScreen(),
                    2 => const HealthScreen(),
                    3 => const TripsScreen(),
                    _ => const ProfileScreen(),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _go,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.speed_rounded), label: 'Live'),
          NavigationDestination(
            icon: Icon(Icons.favorite_rounded),
            label: 'Health',
          ),
          NavigationDestination(
            icon: Icon(Icons.route_rounded),
            label: 'Trips',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_rounded),
            label: 'Profile',
          ),
        ],
      ),
    ),
  );
}

/// Says when the numbers are not from a real car. A real car needs no strip.
class _SampleNotice extends StatelessWidget {
  const _SampleNotice();

  @override
  Widget build(BuildContext context) {
    final sample = showsSample(context);
    final obd = ServicesScope.of(context).obd;
    final simulated =
        obd.status != ObdConnectionStatus.disconnected &&
        (obd.device?.isSimulated ?? false);
    final demo = ServicesScope.of(context).session.selected?.demo ?? false;
    if (!sample && !simulated && !demo) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: AppColors.surfaceHigh,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
      child: Text(
        sample
            ? 'Sample data, not from a car'
            : demo
            ? 'Demo car with pretend drives'
            : 'Simulated car, not a real one',
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppColors.text,
        ),
      ),
    );
  }
}
