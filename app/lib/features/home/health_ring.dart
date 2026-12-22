import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/car_photo.dart';
import '../../core/widgets/motion.dart';
import '../../models/health.dart';
import '../health/health_detail_screen.dart';
import '../health/health_state.dart';

/// The car inside a ring of four parts, one for each fault family.
///
/// A part that needs attention beats a few times and then rests, so it is
/// noticed without moving forever.
class HealthRing extends StatefulWidget {
  const HealthRing({super.key, required this.health});
  final List<FamilyHealth> health;

  @override
  State<HealthRing> createState() => _HealthRingState();
}

class _HealthRingState extends State<HealthRing>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!MediaQuery.disableAnimationsOf(context)) _beat.forward();
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  FamilyHealth _of(FaultFamily family) =>
      widget.health.firstWhere((h) => h.family == family);

  @override
  Widget build(BuildContext context) {
    // Clockwise from the top right.
    final parts = [
      _of(FaultFamily.battery),
      _of(FaultFamily.idle),
      _of(FaultFamily.fuel),
      _of(FaultFamily.cooling),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final width = math.min(box.maxWidth, 420.0);
        final ring = width * .84;
        // Larger labels need more room above and below the ring.
        final extra = (MediaQuery.textScalerOf(context).scale(14) / 14 - 1)
            .clamp(0.0, 2.0);
        return Center(
          child: SizedBox(
            width: width,
            height: ring + 34 + extra * 110,
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Reveal(
                  duration: const Duration(milliseconds: 1500),
                  builder: (context, t) => AnimatedBuilder(
                    animation: _beat,
                    builder: (context, _) => CustomPaint(
                      size: Size.square(ring),
                      painter: _RingPainter(parts, t, _beat.value),
                    ),
                  ),
                ),
                CarPhoto(width: width),
                _label(parts[3], Alignment.topLeft, width),
                _label(parts[0], Alignment.topRight, width),
                _label(parts[2], Alignment.bottomLeft, width),
                _label(parts[1], Alignment.bottomRight, width),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _label(FamilyHealth health, Alignment corner, double width) {
    final text = Theme.of(context).textTheme;
    final right = corner.x > 0;
    final urdu = AppScope.of(context).language == AppLanguage.urdu;
    final color = stateColor(health.state);
    return Align(
      alignment: corner,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: width * .4,
          minHeight: 48,
          minWidth: 48,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => openHealthDetail(context, health),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: corner.y > 0
                ? MainAxisAlignment.end
                : MainAxisAlignment.start,
            crossAxisAlignment: right
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              BiText(
                health.family.label,
                style: text.titleSmall!.copyWith(
                  color: health.state == HealthState.attention
                      ? color
                      : AppColors.text,
                ),
              ),
              BiText(
                health.short,
                style: text.bodySmall!.copyWith(
                  color: color,
                  height: urdu ? 1.75 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.parts, this.reveal, this.beat);
  final List<FamilyHealth> parts;
  final double reveal;
  final double beat;

  @override
  void paint(Canvas canvas, Size size) {
    const quarter = math.pi / 2;
    const gap = .16;
    final stroke = size.width * .056;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < parts.length; i++) {
      final part = parts[i];
      final start = -quarter + i * quarter + gap / 2;
      void arc(double fraction, Color color, double width) => canvas.drawArc(
        rect.deflate(stroke / 2),
        start,
        (quarter - gap) * fraction,
        false,
        paint
          ..color = color
          ..strokeWidth = width,
      );

      arc(1, AppColors.track, stroke);
      // The parts fill one after another.
      final t = ((reveal * 1.6 - i * .2) / 1).clamp(0.0, 1.0);
      if (t == 0) continue;
      switch (part.state) {
        case HealthState.normal:
          arc(t, AppColors.normal, stroke);
        case HealthState.learning:
          final done = part.learning?.fraction ?? 0;
          if (done > 0) arc(done * t, AppColors.learning, stroke);
        case HealthState.attention:
          // Four beats that end at the normal width.
          final swell = math.pow(math.sin(beat * 4 * math.pi), 2).toDouble();
          arc(t, AppColors.warning, stroke * (1 + .4 * swell));
      }
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.parts != parts || old.reveal != reveal || old.beat != beat;
}
