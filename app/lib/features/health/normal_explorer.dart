import 'dart:math' as math;

import 'package:flutter/material.dart' hide Baseline;

import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/panel.dart';
import '../../models/health.dart';
import '../../models/trip.dart';
import '../../services/health/baseline.dart';
import '../../services/health/checks.dart';
import '../../services/health/condition_model.dart';

/// PulseDrive's main idea to touch: change the driving, the AC or the heat and
/// see what is normal for this car move with it. Where the car has not been
/// driven like that, it says so instead of guessing.
class NormalExplorer extends StatefulWidget {
  const NormalExplorer(this.baseline, {super.key});
  final Baseline baseline;

  @override
  State<NormalExplorer> createState() => _NormalExplorerState();
}

class _NormalExplorerState extends State<NormalExplorer> {
  late Pace _pace;
  late AcState _ac;
  double _heat = 0;
  late final double _coldest, _hottest;

  /// The scale stays the same while the band moves on it.
  late final double _low, _high;

  /// (low, high) of the last known band, from which the next one moves.
  late Offset _last = Offset(_low, _low);

  Check get _check => widget.baseline.check;

  @override
  void initState() {
    super.initState();
    final windows = [for (final w in widget.baseline.windows) w.window];
    // Start where the car was driven most.
    T most<T>(Iterable<T> all) {
      final n = <T, int>{};
      for (final v in all) {
        n[v] = (n[v] ?? 0) + 1;
      }
      return n.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    }

    _pace = most(windows.map(Pace.of));
    _ac = most([
      for (final w in windows)
        if (!_check.byPace || Pace.of(w) == _pace) w.ac,
    ]);
    if (_check.byAmbient) {
      _heat = median([
        for (final w in windows)
          if (w.ac == _ac && (!_check.byPace || Pace.of(w) == _pace))
            w.ambient!,
      ]).roundToDouble();
      final (cold, hot) = widget.baseline.ambientRange!;
      // A little beyond what was learnt, so its edge can be seen.
      _coldest = (cold - 5).floorToDouble();
      _hottest = (hot + 5).ceilToDouble();
    }
    final values = [for (final w in windows) _check.actual(w)!]..sort();
    final low = percentile(values, .01), high = percentile(values, .99);
    final room = math.max((high - low) * .15, 1e-3);
    _low = low - room;
    _high = high + room;
  }

  static const _acLabels = {
    AcState.off: Bi('AC off', 'اے سی بند'),
    AcState.on: Bi('AC on', 'اے سی آن'),
    AcState.unknown: Bi('AC not noted', 'اے سی معلوم نہیں'),
  };

  Widget _choice<T>(
    Iterable<(T, Bi)> options,
    T selected,
    ValueChanged<T> onPick,
  ) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final (value, label) in options)
          ChoiceChip(
            label: BiText(label),
            selected: value == selected,
            onSelected: (_) => setState(() => onPick(value)),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final band = widget.baseline.normalFor(
      pace: _pace,
      ac: _ac,
      ambient: _heat,
    );
    if (band != null) _last = Offset(band.low, band.high);
    final acSeen = {for (final w in widget.baseline.windows) w.window.ac};
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            band == null
                ? 'Not learnt yet'
                : '${_check.format(band.low)} to ${_check.format(band.high)} '
                      '${_check.unit}',
            style: text.headlineSmall!.copyWith(
              color: band == null ? AppColors.textSoft : AppColors.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          BiText(
            band == null
                ? const Bi(
                    'The car has not been driven like this enough, so PulseDrive '
                        'does not guess.',
                    'گاڑی ایسے حالات میں کافی نہیں چلی، اس لیے اندازہ نہیں لگایا جاتا۔',
                  )
                : const Bi(
                    'Usual for this car: 9 of 10 readings in these conditions',
                    'اس گاڑی کا معمول: ان حالات میں 10 میں سے 9 ریڈنگز',
                  ),
            style: text.bodySmall,
          ),
          const SizedBox(height: 14),
          ExcludeSemantics(
            child: SizedBox(
              height: 14,
              child: TweenAnimationBuilder<Offset>(
                tween: Tween(end: _last),
                duration: motionTime(
                  context,
                  const Duration(milliseconds: 350),
                ),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => CustomPaint(
                  painter: _BandPainter(
                    (v.dx - _low) / (_high - _low),
                    (v.dy - _low) / (_high - _low),
                    known: band != null,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_check.format(_low), style: text.bodySmall),
              Text(
                '${_check.format(_high)} ${_check.unit}',
                style: text.bodySmall,
              ),
            ],
          ),
          if (_check.byPace)
            _choice(
              [for (final p in Pace.values) (p, p.label)],
              _pace,
              (p) => _pace = p,
            ),
          if (_check.byAc)
            _choice(
              [
                for (final MapEntry(:key, :value) in _acLabels.entries)
                  if (key != AcState.unknown || acSeen.contains(key))
                    (key, value),
              ],
              _ac,
              (a) => _ac = a,
            ),
          if (_check.byAmbient) ...[
            const SizedBox(height: 14),
            Text('${_heat.round()} °C outside', style: text.titleSmall),
            Slider(
              value: _heat.clamp(_coldest, _hottest),
              min: _coldest,
              max: _hottest,
              divisions: (_hottest - _coldest).round(),
              semanticFormatterCallback: (v) => '${v.round()} °C outside',
              onChanged: (v) => setState(() => _heat = v.roundToDouble()),
            ),
          ],
        ],
      ),
    );
  }
}

class _BandPainter extends CustomPainter {
  _BandPainter(this.from, this.to, {required this.known});
  final double from, to;
  final bool known;

  @override
  void paint(Canvas canvas, Size size) {
    RRect bar(double a, double b, double h) => RRect.fromRectAndRadius(
      Rect.fromLTRB(a, (size.height - h) / 2, b, (size.height + h) / 2),
      Radius.circular(h / 2),
    );
    canvas.drawRRect(bar(0, size.width, 8), Paint()..color = AppColors.track);
    if (!known) return;
    final a = from.clamp(0.0, 1.0) * size.width;
    final b = math.max(to.clamp(0.0, 1.0) * size.width, a + 6);
    canvas.drawRRect(
      bar(a, b, size.height),
      Paint()..color = AppColors.primary,
    );
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.from != from || old.to != to || old.known != known;
}
