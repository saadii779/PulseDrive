import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/motion.dart';
import '../../models/health.dart';

/// The evidence behind an alert: how far each trip was from normal.
class TripTrendChart extends StatelessWidget {
  const TripTrendChart(this.alert, {super.key});
  final HealthAlert alert;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall!;
    final over = alert.perTrip.where((v) => v > alert.limit).length;
    return Semantics(
      label:
          'The last $over of ${alert.perTrip.length} trips were more than '
          '${alert.limit} ${alert.unit} above normal. The latest was '
          '${alert.perTrip.last} ${alert.unit} above.',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 150,
              child: Reveal(
                builder: (_, t) =>
                    CustomPaint(painter: _TrendPainter(alert, small, t)),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('${alert.perTrip.length} trips ago', style: small),
                Text('Latest trip', style: small),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.alert, this.style, this.t);
  final HealthAlert alert;
  final TextStyle style;

  /// How far the bars have grown, 0 to 1.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    const top = 20.0;
    final values = alert.perTrip;
    final hi = math.max(values.reduce(math.max), alert.limit) * 1.05;
    final lo = math.min(0.0, values.reduce(math.min)) * 1.2;
    double y(double v) => top + (size.height - top) * (hi - v) / (hi - lo);
    final slot = size.width / values.length;
    final width = math.min(26.0, slot * .6);

    void label(String text, Offset at, {bool center = false}) {
      final p = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, at - Offset(center ? p.width / 2 : 0, p.height));
    }

    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      final x = slot * (i + .5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            x - width / 2,
            math.min(y(v * t), y(0)),
            x + width / 2,
            math.max(y(v * t), y(0)),
          ),
          const Radius.circular(3),
        ),
        Paint()
          ..color = v > alert.limit ? AppColors.warning : AppColors.borderLight,
      );
    }
    canvas.drawLine(
      Offset(0, y(0)),
      Offset(size.width, y(0)),
      Paint()..color = AppColors.textFaint,
    );
    final dash = Paint()
      ..color = AppColors.warning
      ..strokeWidth = 1.2;
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(
        Offset(x, y(alert.limit)),
        Offset(math.min(x + 4, size.width), y(alert.limit)),
        dash,
      );
    }
    label('Alert limit', Offset(0, y(alert.limit) - 2));
    label(
      '+${values.last.toStringAsFixed(1)} ${alert.unit}',
      Offset(slot * (values.length - .5), y(values.last) - 2),
      center: true,
    );
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.alert != alert || old.t != t;
}
