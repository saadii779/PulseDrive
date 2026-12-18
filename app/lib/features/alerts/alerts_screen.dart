import 'package:flutter/material.dart';

import '../../core/widgets/empty_state.dart';

/// UI5 Alerts. Filled once detection runs (E4, E5, E12–E15).
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Alerts')),
      body: const EmptyState(
        icon: Icons.notifications_none,
        title: 'No alerts',
        message:
            'Early warnings appear here with the fault family, the evidence '
            'and a suggested next step.',
      ),
    );
  }
}
