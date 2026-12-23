import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'motion.dart';

/// The car. With [arrive] it drives in from the right, dips its nose as it
/// brakes, and switches its headlights on.
/// Photo credit: `assets/car/CREDIT.txt`, also shown in About.
class CarPhoto extends StatelessWidget {
  const CarPhoto({super.key, required this.width, this.arrive = true});

  static const asset = 'assets/car/civic.webp';
  static const _ratio = 1100 / 551;

  /// How long the whole arrival takes.
  static const arrival = Duration(milliseconds: 1900);

  final double width;
  final bool arrive;

  /// Decodes the photo before the first screen, so that the car does not pop in
  /// halfway through its arrival. Never holds the app up for long.
  static Future<void> preload() {
    final done = Completer<void>();
    void finish() {
      if (!done.isCompleted) done.complete();
    }

    const AssetImage(asset)
        .resolve(ImageConfiguration.empty)
        .addListener(
          ImageStreamListener((_, _) => finish(), onError: (_, _) => finish()),
        );
    return done.future.timeout(
      const Duration(milliseconds: 800),
      onTimeout: () {},
    );
  }

  static const _brake = Cubic(.2, .72, .25, 1);
  static const _stopped = .62;

  /// Nose down while braking, then one small rebound. In radians.
  static double _pitch(double t) {
    const start = .3;
    if (t <= start || t >= 1) return 0;
    final u = (t - start) / (1 - start);
    return -.034 * math.sin(u * 3 * math.pi) * math.pow(1 - u, 2);
  }

  /// A bright flash as the lights come on, then a soft steady glow.
  static double _lights(double t) {
    const on = _stopped + .06;
    if (t <= on) return 0;
    final u = ((t - on) / .1).clamp(0.0, 1.0);
    final settle = ((t - on - .1) / (1 - on - .1)).clamp(0.0, 1.0);
    return u * (1 - .5 * Curves.easeInOut.transform(settle));
  }

  @override
  Widget build(BuildContext context) {
    final height = width / _ratio;
    // Boundaries keep the blur and the photo as ready-made layers, so a frame
    // only has to move them.
    final shadow = RepaintBoundary(
      child: ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 9, sigmaY: 5),
        child: Container(
          width: width * .8,
          height: height * .09,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(height),
            color: const Color(0x800D2A1E),
          ),
        ),
      ),
    );
    final photo = RepaintBoundary(
      child: Image.asset(asset, width: width, height: height),
    );

    Widget at(BuildContext context, double t) {
      final drive = _brake.transform((t / _stopped).clamp(0.0, 1.0));
      return Transform.translate(
        offset: Offset((1 - drive) * MediaQuery.sizeOf(context).width, 0),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned(left: width * .1, bottom: height * .05, child: shadow),
              Transform.rotate(
                angle: _pitch(t),
                // Around the rear wheel.
                alignment: const Alignment(.85, .7),
                child: CustomPaint(
                  foregroundPainter: _Headlights(_lights(t)),
                  child: photo,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ExcludeSemantics(
      child: arrive
          ? Reveal(duration: arrival, curve: Curves.linear, builder: at)
          : at(context, 1),
    );
  }
}

class _Headlights extends CustomPainter {
  _Headlights(this.level);
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    if (level == 0) return;
    for (final (x, y, reach) in [(.075, .53, .075), (.465, .575, .1)]) {
      final centre = Offset(size.width * x, size.height * y);
      final radius = size.width * reach * (.7 + .5 * level);
      canvas.drawCircle(
        centre,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              const Color(0xFFFFFFFF).withValues(alpha: level),
              const Color(0xFFFFF3C4).withValues(alpha: .6 * level),
              const Color(0x00FFF3C4),
            ],
            stops: const [0, .3, 1],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_Headlights old) => old.level != level;
}
