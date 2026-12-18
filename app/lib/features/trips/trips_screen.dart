import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/trip.dart';
import '../../services/session/drive_session.dart';
import 'trip_detail_screen.dart';
import 'trips_controller.dart';

/// UI6 Trip History (E6): every recorded drive, newest first.
class TripsScreen extends StatefulWidget {
  const TripsScreen({super.key});

  @override
  State<TripsScreen> createState() => _TripsScreenState();
}

class _TripsScreenState extends State<TripsScreen> {
  @override
  void initState() {
    super.initState();
    context.read<TripsController>().reload();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<TripsController>();
    final session = context.watch<DriveSession>();
    final names = {for (final v in session.vehicles) v.id: v.name};
    return Scaffold(
      appBar: AppBar(title: const Text('Trips')),
      body: RefreshIndicator(
        onRefresh: controller.reload,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (session.vehicles.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('All'),
                    selected: controller.vehicleFilter == null,
                    onSelected: (_) => controller.vehicleFilter = null,
                  ),
                  for (final v in session.vehicles)
                    ChoiceChip(
                      label: Text(v.name),
                      selected: controller.vehicleFilter == v.id,
                      onSelected: (_) => controller.vehicleFilter = v.id,
                    ),
                ],
              ),
            if (!controller.loading && controller.list.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 40),
                child: EmptyState(
                  icon: Icons.route,
                  title: 'No trips yet',
                  message: 'Connect in the car and start the engine.',
                ),
              ),
            for (final trip in controller.list)
              _TripRow(
                trip: trip,
                carName: controller.vehicleFilter == null
                    ? names[trip.vehicleId]
                    : null,
              ),
            if (controller.list.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Storage used: '
                '${(controller.storageBytes / (1024 * 1024)).toStringAsFixed(1)} MB',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.slate),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.trip, this.carName});
  final Trip trip;
  final String? carName;

  IconData get _icon => switch (trip.endReason) {
    TripEndReason.engineOff => Icons.flag_outlined,
    TripEndReason.adapterLost => Icons.bluetooth_disabled,
    TripEndReason.user => Icons.stop_circle_outlined,
    TripEndReason.interrupted => Icons.warning_amber_rounded,
    null => Icons.fiber_manual_record,
  };

  @override
  Widget build(BuildContext context) {
    final chips = [
      if (trip.isShort) 'Short',
      if (trip.endReason == TripEndReason.interrupted) 'Interrupted',
      if (trip.tag != TripTag.normal) tagText(trip.tag),
    ];
    return Card(
      child: ListTile(
        leading: Icon(
          _icon,
          color: trip.endReason == TripEndReason.interrupted
              ? AppColors.amberDark
              : AppColors.teal,
        ),
        title: Text(tripDate(trip)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                ?carName,
                durationText(trip.duration),
                distanceText(trip.distanceKm),
                plural(trip.acEventCount, 'AC change'),
              ].join(' · '),
            ),
            if (chips.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final c in chips)
                      Chip(
                        label: Text(c),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: trip.isOpen
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => TripDetailScreen(tripId: trip.id),
                ),
              ),
      ),
    );
  }
}
