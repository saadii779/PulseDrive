import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/app_services.dart';
import 'core/navigation/shell_navigation.dart';
import 'core/theme/app_theme.dart';
import 'features/auth/auth_gate.dart';
import 'features/shell/home_shell.dart';
import 'features/trips/trips_controller.dart';

class PulseDriveApp extends StatelessWidget {
  const PulseDriveApp({super.key, required this.services});

  /// Created once in main(); tests pass services wired to a fake car.
  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider.value(value: services),
        ChangeNotifierProvider(create: (_) => ShellNavigation()),
        ChangeNotifierProvider.value(value: services.obd),
        ChangeNotifierProvider.value(value: services.recorder),
        ChangeNotifierProvider.value(value: services.session),
        Provider.value(value: services.trips),
        Provider.value(value: services.vehicles),
        Provider.value(value: services.exporter),
        Provider.value(value: services.background),
        Provider.value(value: services.location),
        ChangeNotifierProvider.value(value: services.auth),
        ChangeNotifierProvider(
          create: (_) => TripsController(
            trips: services.trips,
            recorder: services.recorder,
          ),
        ),
      ],
      child: MaterialApp(
        title: 'PulseDrive',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: const AuthGate(child: HomeShell()),
      ),
    );
  }
}
