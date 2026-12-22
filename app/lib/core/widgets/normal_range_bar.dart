import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../models/health.dart';
import '../theme/app_colors.dart';
import 'motion.dart';

/// PulseDrive's main idea in one picture: where the reading is now, against the
/// band that is normal for this car in the present conditions.
class NormalRangeBar extends StatelessWidget {
  const NormalRangeBar(this.range, {super.key});
  final NormalRange range;

  @override
  Widget build(BuildContext context) {
    final language = AppScope.of(context).language;
    final small = Theme.of(context).textTheme.bodySmall;
    final color = range.inside ? AppColors.normal : AppColors.warningText;
    final value = '${range.format(range.value)} ${range.unit}';
    final normal =
        '${range.format(range.low)} to ${range.format(range.high)} ${range.unit}';
    return Semantics(
      label: '${range.signal.of(language)} $value. Normal now is $normal.',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text.rich(
                  TextSpan(
                    text: range.format(range.value),
                    style: TextStyle(
                      fontSize: 26,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: color,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    children: [
                      TextSpan(
                        text: ' ${range.unit}',
                        style: small!.copyWith(color: AppColors.textSoft),
                      ),
                    ],
                  ),
                ),
                Text('Normal now: $normal', style: small),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 18,
              child: Reveal(
                builder: (_, t) =>
                    CustomPaint(painter: _RangePainter(range, color, t)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RangePainter extends CustomPainter {
  _RangePainter(this.range, this.color, this.t);
  final NormalRange range;
  final Color color;

  /// The marker slides from the middle of the normal band to the reading.
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    double x(double v) =>
        ((v - range.scaleMin) / (range.scaleMax - range.scaleMin)).clamp(
          0.0,
          1.0,
        ) *
        size.width;
    final y = size.height / 2;
    RRect bar(double from, double to, double h) => RRect.fromRectAndRadius(
      Rect.fromLTRB(from, y - h / 2, to, y + h / 2),
      Radius.circular(h / 2),
    );
    canvas.drawRRect(bar(0, size.width, 6), Paint()..color = AppColors.track);
    canvas.drawRRect(
      bar(x(range.low), x(range.high), 6),
      Paint()..color = AppColors.normal,
    );
    final middle = (range.low + range.high) / 2;
    final at = x(middle + (range.value - middle) * t)
        .clamp(4.0, size.width - 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(at, y), width: 5, height: size.height),
        const Radius.circular(3),
      ),
      Paint()..color = AppColors.text,
    );
  }

  @override
  bool shouldRepaint(_RangePainter old) =>
      old.range != range || old.color != color || old.t != t;
}
