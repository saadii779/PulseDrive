import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/navigation/shell_navigation.dart';
import '../alerts/alerts_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../live/live_screen.dart';
import '../more/more_screen.dart';
import '../trips/trips_screen.dart';

/// Bottom navigation with the five main areas of the app.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key});

  static const _screens = <Widget>[
    DashboardScreen(),
    LiveScreen(),
    TripsScreen(),
    AlertsScreen(),
    MoreScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<ShellNavigation>();
    return Scaffold(
      body: IndexedStack(index: nav.index, children: _screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: nav.index,
        onDestinationSelected: nav.go,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.speed_outlined),
            selectedIcon: Icon(Icons.speed),
            label: 'Live',
          ),
          NavigationDestination(
            icon: Icon(Icons.route_outlined),
            selectedIcon: Icon(Icons.route),
            label: 'Trips',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_outlined),
            selectedIcon: Icon(Icons.notifications),
            label: 'Alerts',
          ),
          NavigationDestination(icon: Icon(Icons.menu), label: 'More'),
        ],
      ),
    );
  }
}
