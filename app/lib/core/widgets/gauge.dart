// Adapted from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/core/widgets/telemetry_gauge.dart, used with credit. PulseDrive changes:
// the band that is normal for the car can be drawn on the dial, and the needle
// is hidden when there is no reading.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'motion.dart';

class Gauge extends StatelessWidget {
  const Gauge({
    super.key,
    required this.label,
    required this.unit,
    required this.value,
    required this.maximum,
    this.minimum = 0,
    this.divisions = 6,
    this.tickDivisor = 1,
    this.normal,
  });
  final String label;
  final String unit;

  /// Null when there is no reading; the dial then shows "--", never zero.
  final double? value;
  final double minimum;
  final double maximum;
  final int divisions;
  final double tickDivisor;
  final (double, double)? normal;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final text = v == null ? '--' : v.round().toString();
    final outside =
        v != null && normal != null && (v < normal!.$1 || v > normal!.$2);
    return Semantics(
      label: v == null ? '$label: no reading' : '$label: $text $unit',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            AspectRatio(
              aspectRatio: 1,
              child: LayoutBuilder(
                builder: (context, box) {
                  final d = box.maxWidth;
                  return TweenAnimationBuilder<double>(
                    // Only the needle moves; the number is always the reading.
                    tween: Tween(begin: minimum, end: v ?? minimum),
                    duration: motionTime(
                      context,
                      const Duration(milliseconds: 1200),
                    ),
                    curve: const NeedleCurve(),
                    builder: (context, needle, child) => CustomPaint(
                      painter: _GaugePainter(
                        this,
                        outside ? AppColors.warning : AppColors.primary,
                        v == null ? null : needle,
                      ),
                      child: child,
                    ),
                    child: Padding(
                      padding: EdgeInsets.only(top: d * .60),
                      child: Column(
                        children: [
                          SizedBox(
                            // Narrow enough to stay clear of the end labels.
                            width: d * .34,
                            height: d * .22,
                            child: FittedBox(
                              child: Text(
                                text,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.text,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            height: d * .09,
                            child: FittedBox(
                              child: Text(
                                unit,
                                style: const TextStyle(
                                  color: AppColors.textSoft,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.gauge, this.accent, this.needle);
  final Gauge gauge;
  final Color accent;

  /// Where the needle points now, or null when there is no reading.
  final double? needle;

  static const _start = math.pi * .75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * .46;
    Offset point(double a, double r) =>
        center + Offset(math.cos(a) * r, math.sin(a) * r);
    double fraction(double v) =>
        ((v - gauge.minimum) / (gauge.maximum - gauge.minimum)).clamp(0.0, 1.0);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    void arc(double from, double to, Color color, double r) => canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      _start + _sweep * from,
      _sweep * (to - from),
      false,
      line
        ..color = color
        ..strokeWidth = size.width * .025,
    );

    arc(0, 1, AppColors.track, radius);
    final value = needle;
    if (value != null) arc(0, fraction(value), accent, radius);

    final ticks = gauge.divisions * 5;
    for (var i = 0; i <= ticks; i++) {
      final angle = _start + _sweep * i / ticks;
      final major = i % 5 == 0;
      canvas.drawLine(
        point(angle, radius - size.width * .045),
        point(angle, radius - size.width * (major ? .095 : .07)),
        line
          ..color = major ? AppColors.textSoft : AppColors.borderLight
          ..strokeWidth = major ? 1.8 : 1,
      );
      if (!major) continue;
      final tick =
          ((gauge.minimum + (gauge.maximum - gauge.minimum) * i / ticks) /
                  gauge.tickDivisor)
              .round();
      final text = TextPainter(
        text: TextSpan(
          text: gauge.tickDivisor == 1000 && tick != 0 ? '${tick}k' : '$tick',
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: (size.width * .055).clamp(9, 13),
            color: AppColors.textSoft,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        point(angle, radius - size.width * .16) -
            Offset(text.width / 2, text.height / 2),
      );
    }
    final normal = gauge.normal;
    if (normal != null) {
      arc(
        fraction(normal.$1),
        fraction(normal.$2),
        AppColors.normal,
        radius - size.width * .04,
      );
    }
    if (value == null) return;
    final angle = _start + _sweep * fraction(value);
    final w = size.width * .012;
    Offset p(double a, double r) => point(a, r);
    final tip = p(angle, radius * .58);
    final left = p(angle + math.pi / 2, w);
    final tail = p(angle + math.pi, radius * .12);
    final right = p(angle - math.pi / 2, w);
    canvas
      ..drawPath(
        Path()..addPolygon([tip, left, tail, right], true),
        Paint()..color = accent,
      )
      ..drawCircle(center, size.width * .026, Paint()..color = accent)
      ..drawCircle(
        center,
        size.width * .010,
        Paint()..color = AppColors.surface,
      );
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.needle != needle ||
      old.gauge.normal != gauge.normal ||
      old.accent != accent;
}
