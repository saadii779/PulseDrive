import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/driving_state_style.dart';
import '../../../core/theme/app_colors.dart';
import '../../../services/driving/driving_state.dart';
import '../../../services/recording/trip_recorder.dart';

/// The driving state as training sees it (5-second windows, Arslan's rules), and,
/// during a trip, a passenger's Correct / Wrong check of it.
class DrivingStateCard extends StatefulWidget {
  const DrivingStateCard({super.key});

  @override
  State<DrivingStateCard> createState() => _DrivingStateCardState();
}

class _DrivingStateCardState extends State<DrivingStateCard> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    // The age line and "No data" need a clock even when no reading arrives.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _save(
    TripRecorder recorder,
    DrivingState shown,
    DrivingState actual,
  ) async {
    final saved = await recorder.label(actual, shown: shown);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !saved
              ? 'Not saved: the trip has ended'
              : actual == shown
              ? 'Saved: ${shown.label} is correct'
              : 'Saved: actually ${actual.label} (app said ${shown.label})',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _wrong(TripRecorder recorder, DrivingState shown) async {
    final actual = await showModalBottomSheet<DrivingState>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'What is the car actually doing?',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            for (final s in DrivingState.passengerChoices)
              if (s != shown)
                ListTile(
                  key: Key('actual-${s.id}'),
                  leading: Icon(stateIcon(s), color: stateColor(s)),
                  title: Text(s.label),
                  onTap: () => Navigator.of(context).pop(s),
                ),
          ],
        ),
      ),
    );
    if (actual != null) await _save(recorder, shown, actual);
  }

  @override
  Widget build(BuildContext context) {
    final recorder = context.watch<TripRecorder>();
    final snap = recorder.drivingState;
    final state = snap.state;
    final w = snap.window;
    final age = w == null
        ? null
        : DateTime.now().toUtc().difference(
            w.start.add(const Duration(seconds: 5)),
          );
    final note = switch (state) {
      DrivingState.reading => 'Waiting for the first 5 seconds of readings.',
      DrivingState.noData => 'No reading for 10 seconds.',
      DrivingState.insufficient =>
        'Speed or RPM missing in the last 5 seconds.',
      _ => null,
    };
    String n(double? v, String unit, [int digits = 0]) =>
        v == null ? '–' : '${v.toStringAsFixed(digits)}$unit';

    return Card(
      key: const Key('driving-state-card'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Driving state',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(stateIcon(state), color: stateColor(state), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    state.label,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (age != null && note == null)
                  Text(
                    age.inSeconds <= 1 ? 'now' : '${age.inSeconds} s ago',
                    style: const TextStyle(color: AppColors.slate),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            if (note != null)
              Text(note, style: const TextStyle(color: AppColors.slate))
            else if (w != null)
              Text(
                'speed ${n(w.speed, ' km/h')} · '
                'accel ${w.acceleration >= 0 ? '+' : ''}'
                '${w.acceleration.toStringAsFixed(1)} m/s² · '
                'load ${n(w.load, '%')} · throttle ${n(w.throttle, '%')}',
                style: const TextStyle(color: AppColors.slate, fontSize: 13),
              ),
            const SizedBox(height: 4),
            const Text(
              'Same 5-second windows and rules as training.',
              style: TextStyle(color: AppColors.slate, fontSize: 11),
            ),
            if (recorder.isRecording) ...[
              const Divider(height: 20),
              const Text(
                'For the passenger: is this right?',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('state-correct'),
                      onPressed: isJudged(state)
                          ? () => _save(recorder, state, state)
                          : null,
                      icon: const Icon(Icons.check),
                      label: const Text('Correct'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('state-wrong'),
                      onPressed: isJudged(state)
                          ? () => _wrong(recorder, state)
                          : null,
                      icon: const Icon(Icons.close),
                      label: const Text('Wrong'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
