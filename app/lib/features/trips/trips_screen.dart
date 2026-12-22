import 'package:flutter/material.dart';

import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/sample_trip.dart';
import 'recorded_trips.dart';
import 'state_bar.dart';
import 'trip_detail_screen.dart';

class TripsScreen extends StatelessWidget {
  const TripsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      showsSample(context) ? const _SampleTrips() : const RecordedTrips();
}

class _SampleTrips extends StatelessWidget {
  const _SampleTrips();

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
    children: [
      Text('Trips', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 14),
      for (final trip in SampleData.trips) ...[
        _TripPanel(trip),
        const SizedBox(height: 12),
      ],
    ],
  );
}

class _TripPanel extends StatelessWidget {
  const _TripPanel(this.trip);
  final SampleTrip trip;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Panel(
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => TripDetailScreen(trip)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(trip.when, style: text.titleMedium)),
              if (trip.flagged != null)
                Icon(
                  Icons.warning_amber_rounded,
                  size: 21,
                  color: AppColors.warning,
                  semanticLabel: '${trip.flagged!.label.en} alert',
                ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            '${trip.km} km in ${trip.minutes} min, ${trip.outsideC} °C outside',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 12),
          StateBar(sampleStates(trip)),
        ],
      ),
    );
  }
}

const _sampleColors = {
  'Idle': AppColors.borderLight,
  'Traffic': Color(0xFFE0A100),
  'Cruising': AppColors.primary,
};

/// A sample trip's minutes, in the shape the state bar draws.
List<(String, Color, int)> sampleStates(SampleTrip trip) => [
  for (final e in trip.stateMinutes.entries)
    ('${e.key} ${e.value} min', _sampleColors[e.key]!, e.value),
];
