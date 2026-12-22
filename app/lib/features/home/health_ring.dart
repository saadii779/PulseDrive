import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/car_photo.dart';
import '../../models/health.dart';
import '../health/health_detail_screen.dart';
import '../health/health_state.dart';

/// The car inside a ring of four parts, one for each fault family.
///
/// A part that needs attention beats a few times and then rests, so it is
/// noticed without moving forever.
class HealthRing extends StatefulWidget {
  const HealthRing({
    super.key,
    required this.health,
    this.arrive = true,
    this.civic = true,
  });
  final List<FamilyHealth> health;

  /// Whether the car drives in first.
  final bool arrive;

  /// The photo is of a Civic, so other cars get a plain drawing.
  final bool civic;

  @override
  State<HealthRing> createState() => _HealthRingState();
}

class _HealthRingState extends State<HealthRing>
    with SingleTickerProviderStateMixin {
  // All in milliseconds. The ring starts as the car comes to a stop.
  late final double _lead = widget.arrive ? 900 : 0;
  late final double _beats = _lead + 1500;
  late final double _total = _beats + _beatCount * _beatTime;
  static const _beatCount = 3;
  static const _beatTime = 1200;

  late final _clock = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _total.round()),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
    } else {
      _clock.forward();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  double _between(double start, double length) =>
      ((_clock.value * _total - start) / length).clamp(0.0, 1.0);

  /// The parts fill one after another, clockwise.
  double _fill(int part) =>
      Curves.easeInOutCubic.transform(_between(_lead + part * 230, 620));

  /// Where the current beat is, 0 to 1; 0 when resting.
  double get _beat => (_between(_beats, _total - _beats) * _beatCount) % 1;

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
                AnimatedBuilder(
                  animation: _clock,
                  builder: (context, _) => CustomPaint(
                    size: Size.square(ring),
                    painter: _RingPainter(parts, [
                      for (var i = 0; i < parts.length; i++) _fill(i),
                    ], _beat),
                  ),
                ),
                if (widget.civic)
                  CarPhoto(width: width, arrive: widget.arrive)
                else
                  Icon(
                    Icons.directions_car_filled_rounded,
                    size: width * .5,
                    color: AppColors.text,
                  ),
                _label(3, parts[3], Alignment.topLeft, width),
                _label(0, parts[0], Alignment.topRight, width),
                _label(2, parts[2], Alignment.bottomLeft, width),
                _label(1, parts[1], Alignment.bottomRight, width),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _label(int part, FamilyHealth health, Alignment corner, double width) {
    final text = Theme.of(context).textTheme;
    final right = corner.x > 0;
    final urdu = AppScope.of(context).language == AppLanguage.urdu;
    final color = stateColor(health.state);
    return Align(
      alignment: corner,
      // Each name appears as its part of the ring fills.
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, child) =>
            Opacity(opacity: _fill(part), child: child),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: width * .4,
            minHeight: 48,
            minWidth: 48,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: health.state == HealthState.unchecked
                ? null
                : () => openHealthDetail(context, health),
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
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.parts, this.fill, this.beat);
  final List<FamilyHealth> parts;
  final List<double> fill;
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
      final t = fill[i];
      if (t == 0) continue;
      switch (part.state) {
        case HealthState.normal:
          arc(t, AppColors.normal, stroke);
        case HealthState.unchecked:
          break; // only the empty track
        case HealthState.learning:
          final done = part.learning?.fraction ?? 0;
          if (done > 0) arc(done * t, AppColors.learning, stroke);
        case HealthState.attention:
          // A ripple leaves the part while it swells and settles.
          if (beat > 0) {
            arc(
              1,
              AppColors.warning.withValues(alpha: .28 * (1 - beat)),
              stroke * (1 + 2.2 * Curves.easeOut.transform(beat)),
            );
          }
          final swell = math.sin(math.pi * math.min(beat * 2, 1));
          arc(t, AppColors.warning, stroke * (1 + .28 * swell));
      }
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.parts != parts || !listEquals(old.fill, fill) || old.beat != beat;
}
