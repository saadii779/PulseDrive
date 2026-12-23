import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/motion.dart';
import '../../models/sample_trip.dart';

/// One signal over a trip.
/// A missing reading breaks the line; nothing is drawn across it.
class SignalChart extends StatelessWidget {
  const SignalChart(this.signal, {super.key, required this.minutes});
  final TripSignal signal;
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall!;
    final read = signal.values.whereType<double>();
    final lo = read.reduce(math.min).toStringAsFixed(signal.decimals);
    final hi = read.reduce(math.max).toStringAsFixed(signal.decimals);
    return Semantics(
      label:
          '${signal.name} over $minutes minutes, from $lo to $hi '
          '${signal.unit}.',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 170,
              child: Reveal(
                duration: const Duration(milliseconds: 1400),
                builder: (_, t) =>
                    CustomPaint(painter: _SignalPainter(signal, small, t)),
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(left: _SignalPainter.gutter),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Start', style: small),
                  Text('$minutes min', style: small),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SignalPainter extends CustomPainter {
  _SignalPainter(this.signal, this.style, this.t);
  final TripSignal signal;
  final TextStyle style;

  /// How much of the trip is drawn, 0 to 1.
  final double t;
  static const gutter = 40.0;

  @override
  void paint(Canvas canvas, Size size) {
    final read = signal.values.whereType<double>();
    var lo = read.reduce(math.min);
    var hi = read.reduce(math.max);
    final pad = (hi - lo) * .08;
    lo -= pad;
    hi += pad;
    double y(double v) => size.height * (hi - v) / (hi - lo);
    double x(int i) =>
        gutter + (size.width - gutter) * i / (signal.values.length - 1);

    for (final v in [hi - pad, lo + pad]) {
      final p = TextPainter(
        text: TextSpan(text: v.toStringAsFixed(signal.decimals), style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset(gutter - 8 - p.width, y(v) - p.height / 2));
    }
    final path = Path();
    var pen = false;
    for (var i = 0; i < signal.values.length; i++) {
      final v = signal.values[i];
      if (v == null) {
        pen = false;
        continue;
      }
      pen ? path.lineTo(x(i), y(v)) : path.moveTo(x(i), y(v));
      pen = true;
    }
    canvas.clipRect(
      Rect.fromLTRB(0, 0, gutter + (size.width - gutter) * t + 2, size.height),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = AppColors.primary,
    );
  }

  @override
  bool shouldRepaint(_SignalPainter old) => old.signal != signal || old.t != t;
}
