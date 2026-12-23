import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/format.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../models/trip.dart';
import 'recorded_trip_screen.dart';

/// The selected car's trips, newest first.
class RecordedTrips extends StatefulWidget {
  const RecordedTrips({super.key});

  @override
  State<RecordedTrips> createState() => _RecordedTripsState();
}

class _RecordedTripsState extends State<RecordedTrips> {
  AppServices? _services;
  StreamSubscription<TripEndReason>? _ended;
  String? _loadedFor;
  List<Trip>? _trips;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = _services = ServicesScope.of(context);
    _ended ??= services.recorder.tripEnded.listen((_) => _load());
    // Runs when the car or the running trip changes.
    final now =
        '${services.session.selected?.id} ${services.recorder.current?.id}';
    if (now != _loadedFor) {
      _loadedFor = now;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    unawaited(_ended?.cancel());
    super.dispose();
  }

  Future<void> _load() async {
    final car = _services!.session.selected?.id;
    if (car == null) return;
    final trips = await _services!.trips.list(vehicleId: car);
    // The person may have switched car while this was loading.
    if (mounted && _services!.session.selected?.id == car) {
      setState(() => _trips = trips);
    }
  }

  Future<void> _exportAll() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final count = await _services!.exporter.shareAll(
        _services!.session.selected!.id,
      );
      if (count == 0) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Nothing to export. Test trips and trips under a minute are '
              'left out.',
            ),
          ),
        );
      }
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export. Free some storage.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final trips = _trips;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
      children: [
        Text('Trips', style: text.headlineSmall),
        const SizedBox(height: 14),
        if (trips == null)
          const LinearProgressIndicator()
        else if (trips.isEmpty)
          Text(
            'No trips for ${_services!.session.selected?.name} yet. Connect '
            'the adapter from Home and drive; the trip appears here when the '
            'engine stops.',
            style: text.bodyMedium,
          )
        else ...[
          for (final trip in trips) ...[
            _TripPanel(trip, onChanged: _load),
            const SizedBox(height: 12),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _exportAll,
              icon: const Icon(Icons.ios_share_rounded, size: 19),
              label: const Text('Export all trips as CSV'),
            ),
          ),
        ],
      ],
    );
  }
}

class _TripPanel extends StatelessWidget {
  const _TripPanel(this.trip, {required this.onChanged});
  final Trip trip;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final codes = trip.storedCodes ?? const <String>[];
    return Panel(
      onTap: trip.isOpen
          ? null
          : () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => RecordedTripScreen(trip),
                ),
              );
              await onChanged();
            },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tripDate(trip), style: text.titleMedium),
          const SizedBox(height: 3),
          Text(
            trip.isOpen
                ? 'Recording now'
                : '${distanceText(trip.distanceKm)} in '
                      '${durationText(trip.duration)}',
            style: text.bodyMedium,
          ),
          if (trip.tag != TripTag.normal)
            Text(
              isSimulated(trip) ? 'Simulated car' : tagText(trip.tag),
              style: text.bodySmall,
            ),
          if (codes.isNotEmpty)
            Text(
              'Codes: ${codes.join(', ')}',
              style: text.bodySmall!.copyWith(color: AppColors.warningText),
            ),
        ],
      ),
    );
  }
}
