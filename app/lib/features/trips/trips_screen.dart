import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/trip.dart';
import 'trip_detail_screen.dart';

class TripsScreen extends StatelessWidget {
  const TripsScreen({super.key});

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
          StateBar(trip.stateMinutes),
        ],
      ),
    );
  }
}

const _stateColors = {
  'Idle': AppColors.borderLight,
  'Traffic': Color(0xFFE0A100),
  'Cruising': AppColors.primary,
};

/// How the trip was split between driving states.
class StateBar extends StatelessWidget {
  const StateBar(this.minutes, {super.key});
  final Map<String, int> minutes;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Row(
          spacing: 3,
          children: [
            for (final e in minutes.entries)
              Expanded(
                flex: e.value,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: _stateColors[e.key],
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          for (final e in minutes.entries)
            Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(
                        Icons.circle,
                        size: 9,
                        color: _stateColors[e.key],
                      ),
                    ),
                  ),
                  TextSpan(text: '${e.key} ${e.value} min'),
                ],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    ],
  );
}
