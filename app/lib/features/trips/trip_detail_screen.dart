import 'package:flutter/material.dart';

import '../../models/sample_trip.dart';
import 'signal_chart.dart';
import 'state_bar.dart';
import 'trips_screen.dart';

class TripDetailScreen extends StatelessWidget {
  const TripDetailScreen(this.trip, {super.key});
  final SampleTrip trip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ac = trip.acMinutes;
    return Scaffold(
      appBar: AppBar(title: Text(trip.when)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text('Sample data, not from a car', style: text.bodySmall),
          const SizedBox(height: 14),
          for (final (name, value) in [
            ('Distance', '${trip.km} km'),
            ('Duration', '${trip.minutes} min'),
            ('Outside', '${trip.outsideC} °C'),
            ('AC on', ac == null ? 'Not recorded' : '$ac min'),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(child: Text(name, style: text.bodyMedium)),
                  Text(value, style: text.titleMedium),
                ],
              ),
            ),
          const SizedBox(height: 16),
          StateBar(sampleStates(trip)),
          for (final signal in trip.signals) ...[
            const SizedBox(height: 26),
            Text('${signal.name} (${signal.unit})', style: text.titleLarge),
            const SizedBox(height: 10),
            SignalChart(signal, minutes: trip.minutes),
          ],
          if (trip.signals.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'A break in the line means the adapter gave no reading.',
              style: text.bodySmall,
            ),
          ] else ...[
            const SizedBox(height: 24),
            Text(
              'This sample trip has no graphs. Open today\'s trip to see them.',
              style: text.bodyMedium,
            ),
          ],
        ],
      ),
    );
  }
}
