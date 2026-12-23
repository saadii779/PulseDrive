import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/driving_state_style.dart';
import '../../core/format.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../services/obd/simulated_car.dart';
import '../../services/quality/plot_points.dart';
import 'loaded_trip.dart';
import 'recorded_chart.dart';
import 'state_bar.dart';

bool isSimulated(Trip trip) => trip.adapterName == SimulatedCar.device.name;

/// One recorded trip: summary, graphs, tag, export and delete.
class RecordedTripScreen extends StatefulWidget {
  const RecordedTripScreen(this.trip, {super.key});
  final Trip trip;

  @override
  State<RecordedTripScreen> createState() => _RecordedTripScreenState();
}

class _RecordedTripScreenState extends State<RecordedTripScreen> {
  static const _maxCharts = 3;

  /// Graphs opened first: the fault families' own signals.
  static const _first = [ObdParameter.coolant, ObdParameter.batteryVoltage];

  late Trip _trip = widget.trip;
  LoadedTrip? _loaded;
  bool _failed = false;
  bool _started = false;
  final _shown = <ObdParameter>[];
  RangeValues _window = const RangeValues(0, 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final trips = ServicesScope.read(context).trips;
    try {
      final loaded = await loadTrip(trips, _trip, await trips.events(_trip.id));
      if (!mounted) return;
      setState(() {
        _loaded = loaded;
        _shown.addAll(_first.where(loaded.samples.containsKey));
        if (_shown.isEmpty) _shown.addAll(loaded.samples.keys.take(1));
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  void _say(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _export() async {
    try {
      await ServicesScope.read(context).exporter.shareTrip(_trip.id);
    } catch (_) {
      if (mounted) _say('Could not export this trip. Free some storage.');
    }
  }

  Future<void> _setTag(TripTag tag) async {
    final AppServices(:trips, :learning) = ServicesScope.read(context);
    await trips.updateNotes(_trip.id, tag: tag, note: _trip.note);
    // What is normal may change with it, in either direction.
    unawaited(learning.refresh());
    final trip = await trips.trip(_trip.id);
    if (mounted) setState(() => _trip = trip);
  }

  Future<void> _delete() async {
    final AppServices(:trips, :learning) = ServicesScope.read(context);
    final navigator = Navigator.of(context);
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this trip?'),
        content: const Text(
          'Its readings are removed from this phone. There is no backup, so '
          'this cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep trip'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete trip'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    await trips.delete(_trip.id);
    unawaited(learning.refresh());
    navigator.pop();
  }

  void _toggle(ObdParameter p) => setState(() {
    if (_shown.remove(p)) return;
    if (_shown.length == _maxCharts) _shown.removeAt(0);
    _shown.add(p);
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final loaded = _loaded;
    return Scaffold(
      appBar: AppBar(
        title: Text(tripDate(_trip)),
        actions: [
          IconButton(
            tooltip: 'Export as CSV',
            onPressed: _export,
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          if (isSimulated(_trip)) ...[
            Text('Simulated car, not a real one', style: text.bodySmall),
            const SizedBox(height: 10),
          ],
          for (final (name, value) in [
            ('Distance', distanceText(_trip.distanceKm)),
            ('Duration', durationText(_trip.duration)),
            ('AC', _acText(loaded)),
            ('Trouble codes', _codesText()),
            (
              'Battery before start',
              _trip.restingVoltageV == null
                  ? 'Not measured'
                  : '${_trip.restingVoltageV!.toStringAsFixed(1)} V',
            ),
            ('Ended', endReasonText(_trip.endReason)),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(child: Text(name, style: text.bodyMedium)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: text.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          if (_failed)
            Text('Could not read this trip. Try again.', style: text.bodyMedium)
          else if (loaded == null)
            const LinearProgressIndicator()
          else
            ..._graphs(text, loaded),
          const SizedBox(height: 28),
          Text('What kind of drive was it?', style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            isSimulated(_trip)
                ? 'Simulated trips are always tests.'
                : 'A known fault or a test never teaches PulseDrive what is '
                      'normal.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final tag in TripTag.values)
                ChoiceChip(
                  label: Text(tagText(tag)),
                  selected: _trip.tag == tag,
                  onSelected: isSimulated(_trip) ? null : (_) => _setTag(tag),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
              label: const Text('Delete trip'),
            ),
          ),
        ],
      ),
    );
  }

  String _codesText() {
    final stored = _trip.storedCodes;
    if (stored == null) return 'Not read';
    return stored.isEmpty ? 'None' : stored.join(', ');
  }

  String _acText(LoadedTrip? loaded) {
    if (loaded == null) return '';
    final taps = [
      for (final e in loaded.events)
        if (e.type == TripEventType.ac) e,
    ];
    if (taps.isEmpty) return 'Not recorded';
    final end = _trip.endedAt ?? loaded.span.$2;
    var on = Duration.zero;
    for (var i = 0; i < taps.length; i++) {
      if (taps[i].value != 'on') continue;
      on += (i + 1 < taps.length ? taps[i + 1].at : end).difference(taps[i].at);
    }
    return 'On for ${durationText(on)}';
  }

  List<Widget> _graphs(TextTheme text, LoadedTrip loaded) {
    final states = stateSummary(loaded).time;
    final signals = loaded.quality.signals;
    if (signals.isEmpty) {
      return [Text('This trip has no readings.', style: text.bodyMedium)];
    }
    final (start, end) = loaded.span;
    final total = end.difference(start).inMicroseconds;
    DateTime at(double f) =>
        start.add(Duration(microseconds: (total * f).round()));
    final from = at(_window.start), to = at(_window.end);
    final ac = [
      for (final e in loaded.events)
        if (e.type == TripEventType.ac) (e.at, e.value ?? '?'),
    ];
    return [
      if (states.isNotEmpty)
        StateBar([
          for (final (state, time) in states)
            if (time.inSeconds > 0)
              (
                '${state.label} ${durationText(time)}',
                drivingStateColor(state),
                time.inSeconds,
              ),
        ]),
      const SizedBox(height: 24),
      Text('Graphs', style: text.titleLarge),
      const SizedBox(height: 4),
      Text('Choose up to $_maxCharts.', style: text.bodyMedium),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final p in signals.keys)
            FilterChip(
              label: Text(p.label),
              avatar: signals[p]!.needsLook
                  ? const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppColors.warning,
                    )
                  : null,
              showCheckmark: false,
              selected: _shown.contains(p),
              onSelected: (_) => _toggle(p),
            ),
        ],
      ),
      for (final p in _shown) ...[
        const SizedBox(height: 20),
        Text(
          p.unit.isEmpty ? p.label : '${p.label} (${p.unit})',
          style: text.titleMedium,
        ),
        Text(
          qualitySummary(signals[p]!, intervalText),
          style: text.bodySmall!.copyWith(
            color: signals[p]!.needsLook ? AppColors.warningText : null,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 160,
          child: CustomPaint(
            size: Size.infinite,
            painter: SignalChartPainter(
              ChartData(
                segments: plotSegments(
                  loaded.samples[p]!,
                  signals[p]!,
                  from,
                  to,
                ),
                marks: plotMarks(loaded.samples[p]!, signals[p]!, from, to),
                from: from,
                to: to,
                acChanges: ac,
                gaps: loaded.gaps,
                unit: p.unit,
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 12),
      Text(
        '${localTime(from, _trip.tzOffsetMin, seconds: true)} to '
        '${localTime(to, _trip.tzOffsetMin, seconds: true)}',
        style: text.titleSmall,
      ),
      RangeSlider(
        values: _window,
        divisions: 400,
        semanticFormatterCallback: (v) =>
            localTime(at(v), _trip.tzOffsetMin, seconds: true),
        onChanged: (v) {
          if (v.end - v.start >= .0025) setState(() => _window = v);
        },
      ),
      Text(
        'Drag the ends to zoom in. An orange dot is a reading that looks '
        'wrong, a red tick is a missing one, and a grey band is time without '
        'the adapter.',
        style: text.bodySmall,
      ),
    ];
  }
}
