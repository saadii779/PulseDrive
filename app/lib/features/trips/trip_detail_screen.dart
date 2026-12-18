import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../models/trip.dart';
import '../../models/vehicle.dart';
import '../../services/export/trip_exporter.dart';
import '../../services/storage/trip_repository.dart';
import '../../services/storage/vehicle_repository.dart';
import 'trip_graphs_screen.dart';
import 'trip_quality_loader.dart';
import 'trips_controller.dart';

class _Detail {
  final Trip trip;
  final Vehicle? vehicle;
  final LoadedTrip loaded;
  List<TripEvent> get events => loaded.events;
  const _Detail(this.trip, this.vehicle, this.loaded);
}

/// One trip: what was recorded, its context, and export.
class TripDetailScreen extends StatefulWidget {
  const TripDetailScreen({super.key, required this.tripId});
  final String tripId;

  @override
  State<TripDetailScreen> createState() => _TripDetailScreenState();
}

class _TripDetailScreenState extends State<TripDetailScreen> {
  _Detail? _detail;
  TripTag _tag = TripTag.normal;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final trips = context.read<TripRepository>();
    final vehicles = context.read<VehicleRepository>();
    final trip = await trips.trip(widget.tripId);
    final detail = _Detail(
      trip,
      await vehicles.byId(trip.vehicleId),
      await loadTrip(trips, trip, await trips.events(trip.id)),
    );
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _tag = trip.tag;
      _note.text = trip.note ?? '';
    });
  }

  Future<void> _saveNotes() async {
    final messenger = ScaffoldMessenger.of(context);
    final controller = context.read<TripsController>();
    await context.read<TripRepository>().updateNotes(
      widget.tripId,
      tag: _tag,
      note: _note.text,
    );
    await controller.reload();
    messenger.showSnackBar(const SnackBar(content: Text('Saved')));
  }

  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await context.read<TripExporter>().shareTrip(widget.tripId);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not export this trip.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    final trips = context.read<TripRepository>();
    final controller = context.read<TripsController>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this trip and its readings?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await trips.delete(widget.tripId);
    await controller.reload();
    navigator.pop();
  }

  /// Total seconds between gap_start and gap_end; an open gap runs to the end.
  (int, int) _gaps(Trip trip, List<TripEvent> events) {
    var count = 0;
    var seconds = 0;
    DateTime? open;
    for (final e in events) {
      if (e.type == TripEventType.gapStart) {
        count++;
        open = e.at;
      } else if (e.type == TripEventType.gapEnd && open != null) {
        seconds += e.at.difference(open).inSeconds;
        open = null;
      }
    }
    if (open != null && trip.endedAt != null) {
      seconds += trip.endedAt!.difference(open).inSeconds;
    }
    return (count, seconds);
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    if (detail == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Trip')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final trip = detail.trip;
    final (gapCount, gapSeconds) = _gaps(trip, detail.events);
    final quality = detail.loaded.quality;
    final states = stateSummary(detail.loaded);
    final flagged = quality.needsLook;
    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 130,
            child: Text(label, style: const TextStyle(color: AppColors.slate)),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
    Widget section(String title, List<Widget> children) => Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(tripDate(trip))),
      body: ListView(
        key: const Key('trip-detail'),
        padding: const EdgeInsets.all(16),
        children: [
          section('Summary', [
            row('Car', detail.vehicle?.name ?? '–'),
            row(
              'Time',
              '${localTime(trip.startedAt, trip.tzOffsetMin)} – '
                  '${trip.endedAt == null ? '…' : localTime(trip.endedAt!, trip.tzOffsetMin)}',
            ),
            row('Duration', durationText(trip.duration)),
            row('Distance', distanceText(trip.distanceKm)),
            row('Ended', endReasonText(trip.endReason)),
          ]),
          section('Context', [
            row('Engine check', engineLightText(trip)),
            row(
              'Resting voltage',
              trip.restingVoltageV == null
                  ? 'Not measured, ignition was on at connect'
                  : '${trip.restingVoltageV!.toStringAsFixed(2)} V',
            ),
            row(
              'Location',
              trip.location == null
                  ? 'Not recorded'
                  : '${trip.location!.lat.toStringAsFixed(3)}, '
                        '${trip.location!.lon.toStringAsFixed(3)}',
            ),
            row('AC changes', '${trip.acEventCount}'),
            row(
              'Gaps',
              gapCount == 0
                  ? 'None'
                  : '${plural(gapCount, 'gap')} · $gapSeconds s',
            ),
          ]),
          section('Driving state', [
            if (!states.recorded)
              const Text('Not recorded (trip from before version 0.6).')
            else ...[
              for (final (state, time) in states.time)
                row(
                  state.label,
                  '${(time.inSeconds / 60).toStringAsFixed(1)} min '
                  '(${(100 * time.inMilliseconds / states.total.inMilliseconds).round()}%)',
                ),
              row(
                'Passenger checks',
                states.checked == 0
                    ? 'none'
                    : '${states.checked} checked, ${states.correct} correct '
                          '(${(100 * states.correct / states.checked).round()}%)',
              ),
            ],
          ]),
          section('Readings check', [
            if (quality.signals.isEmpty)
              const Text('No readings saved.')
            else ...[
              Row(
                children: [
                  Icon(
                    flagged == 0
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_rounded,
                    color: flagged == 0 ? AppColors.teal : AppColors.amberDark,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    flagged == 0
                        ? 'Readings look fine'
                        : '${plural(flagged, 'signal')} '
                              '${flagged == 1 ? 'needs' : 'need'} a look',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final MapEntry(key: p, value: q) in quality.signals.entries)
                row(
                  q.needsLook ? '⚠ ${p.label}' : p.label,
                  qualitySummary(q, intervalText),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const Key('open-graphs'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TripGraphsScreen(loaded: detail.loaded),
                    ),
                  ),
                  icon: const Icon(Icons.show_chart),
                  label: const Text('Graphs'),
                ),
              ),
            ],
          ]),
          section('Label', [
            DropdownButton<TripTag>(
              value: _tag,
              isExpanded: true,
              items: [
                for (final tag in TripTag.values)
                  DropdownMenuItem(value: tag, child: Text(tagText(tag))),
              ],
              onChanged: (tag) => setState(() => _tag = tag ?? _tag),
            ),
            TextField(
              controller: _note,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Note',
                hintText: 'e.g. new spark plugs, heavy traffic',
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _saveNotes,
                child: const Text('Save'),
              ),
            ),
          ]),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _busy ? null : _export,
            icon: const Icon(Icons.ios_share),
            label: const Text('Export CSV'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _delete,
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
