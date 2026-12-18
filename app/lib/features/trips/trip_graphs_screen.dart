import 'package:flutter/material.dart';

import '../../core/driving_state_style.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../services/driving/driving_state.dart';
import '../../services/quality/plot_points.dart';
import 'signal_chart.dart';
import 'trip_quality_loader.dart';

/// Graphs of a trip's signals, for checking that the readings are right.
/// Up to [maxCharts] signals stack on one time axis; the slider zooms all of them.
class TripGraphsScreen extends StatefulWidget {
  const TripGraphsScreen({super.key, required this.loaded});
  final LoadedTrip loaded;

  static const maxCharts = 3;

  @override
  State<TripGraphsScreen> createState() => _TripGraphsScreenState();
}

class _TripGraphsScreenState extends State<TripGraphsScreen> {
  late final List<ObdParameter> _signals;
  final _selected = <ObdParameter>[];
  RangeValues _window = const RangeValues(0, 1);

  @override
  void initState() {
    super.initState();
    final q = widget.loaded.quality.signals;
    _signals = q.keys.toList();
    final flagged = _signals.where((p) => q[p]!.needsLook);
    if (flagged.isNotEmpty) {
      _selected.add(flagged.first);
    } else if (_signals.isNotEmpty) {
      _selected.add(_signals.first);
    }
  }

  void _toggle(ObdParameter p) => setState(() {
    if (_selected.remove(p)) return;
    if (_selected.length == TripGraphsScreen.maxCharts) _selected.removeAt(0);
    _selected.add(p);
  });

  @override
  Widget build(BuildContext context) {
    final loaded = widget.loaded;
    final trip = loaded.trip;
    final (start, end) = loaded.span;
    final total = end.difference(start).inMicroseconds;
    DateTime at(double f) =>
        start.add(Duration(microseconds: (total * f).round()));
    final from = at(_window.start), to = at(_window.end);
    final ac = [
      for (final e in loaded.events)
        if (e.type == TripEventType.ac) (e.at, e.value ?? '?'),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Graphs')),
      body: ListView(
        key: const Key('trip-graphs'),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Pick up to ${TripGraphsScreen.maxCharts} signals. '
            '⚠ marks a signal that needs a look.',
            style: const TextStyle(color: AppColors.slate),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final p in _signals)
                FilterChip(
                  label: Text(
                    loaded.quality.signals[p]!.needsLook
                        ? '⚠ ${p.label}'
                        : p.label,
                  ),
                  selected: _selected.contains(p),
                  onSelected: (_) => _toggle(p),
                ),
            ],
          ),
          const SizedBox(height: 12),
          for (final p in _selected) _chart(p, from, to, ac),
          _stateBand(from, to),
          const SizedBox(height: 8),
          Text(
            'Showing ${localTime(from, trip.tzOffsetMin, seconds: true)} – '
            '${localTime(to, trip.tzOffsetMin, seconds: true)}',
            style: const TextStyle(color: AppColors.slate),
          ),
          RangeSlider(
            key: const Key('graph-window'),
            values: _window,
            min: 0,
            max: 1,
            divisions: 400,
            onChanged: (v) {
              if (v.end - v.start < 0.0025) return;
              setState(() => _window = v);
            },
          ),
          const Text(
            'Drag the ends to zoom. When few enough readings are in view, '
            'every single reading is drawn as a dot. Yellow dot: suspicious '
            'reading. Red tick: no data or invalid. Grey band: Bluetooth gap.',
            style: TextStyle(color: AppColors.slate, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _stateBand(DateTime from, DateTime to) {
    final changes = stateChanges(widget.loaded.events);
    if (changes.isEmpty) return const SizedBox.shrink();
    final end = widget.loaded.trip.endedAt ?? widget.loaded.span.$2;
    final present = {for (final c in changes) c.$2};
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Driving state',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          SizedBox(
            key: const Key('state-band'),
            height: 18,
            width: double.infinity,
            child: CustomPaint(
              painter: StateBandPainter(changes, from, to, end),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final s in DrivingState.values)
                if (present.contains(s))
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 10, height: 10, color: stateColor(s)),
                      const SizedBox(width: 4),
                      Text(s.label, style: const TextStyle(fontSize: 12)),
                    ],
                  ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chart(
    ObdParameter p,
    DateTime from,
    DateTime to,
    List<(DateTime, String)> ac,
  ) {
    final samples = widget.loaded.samples[p]!;
    final q = widget.loaded.quality.signals[p]!;
    final data = ChartData(
      segments: plotSegments(samples, q, from, to),
      marks: plotMarks(samples, q, from, to),
      from: from,
      to: to,
      acChanges: ac,
      gaps: widget.loaded.gaps,
      unit: p.unit,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            p.unit.isEmpty ? p.label : '${p.label} (${p.unit})',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text(
            qualitySummary(q, intervalText),
            style: TextStyle(
              color: q.needsLook ? AppColors.amberDark : AppColors.slate,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            key: Key('chart-${p.name}'),
            height: 150,
            width: double.infinity,
            child: CustomPaint(painter: SignalChartPainter(data)),
          ),
        ],
      ),
    );
  }
}

/// A coloured band: which driving state each part of the visible time was in.
class StateBandPainter extends CustomPainter {
  final List<(DateTime, DrivingState)> changes;
  final DateTime from, to, end;
  StateBandPainter(this.changes, this.from, this.to, this.end);

  static const _left = 44.0;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width - _left - 4;
    final span = to.difference(from).inMicroseconds;
    if (span <= 0) return;
    double x(DateTime t) {
      final c = t.isBefore(from) ? from : (t.isAfter(to) ? to : t);
      return _left + width * c.difference(from).inMicroseconds / span;
    }

    for (var i = 0; i < changes.length; i++) {
      final a = changes[i].$1;
      final b = i + 1 < changes.length ? changes[i + 1].$1 : end;
      if (!b.isAfter(from) || !a.isBefore(to)) continue;
      canvas.drawRect(
        Rect.fromLTRB(x(a), 0, x(b), size.height),
        Paint()..color = stateColor(changes[i].$2),
      );
    }
  }

  @override
  bool shouldRepaint(StateBandPainter old) =>
      old.from != from || old.to != to || old.changes != changes;
}
