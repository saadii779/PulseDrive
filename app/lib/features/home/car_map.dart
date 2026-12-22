import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/health.dart';

Color stateColor(HealthState state) => switch (state) {
  HealthState.normal => AppColors.normal,
  HealthState.attention => AppColors.warning,
  HealthState.learning => AppColors.textSoft,
};

IconData stateIcon(HealthState state) => switch (state) {
  HealthState.normal => Icons.check_circle_rounded,
  HealthState.attention => Icons.warning_amber_rounded,
  HealthState.learning => Icons.hourglass_top_rounded,
};

/// The car seen from the side, with each checked system marked where it sits.
class CarMap extends StatelessWidget {
  const CarMap({super.key, required this.health});
  final List<FamilyHealth> health;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: 2.15,
      child: CustomPaint(painter: _CarPainter(health)),
    ),
  );
}

class _CarPainter extends CustomPainter {
  _CarPainter(this.health);
  final List<FamilyHealth> health;

  // Positions in a 430 x 200 drawing, front of the car on the left.
  static const _spots = {
    FaultFamily.cooling: Offset(44, 116),
    FaultFamily.battery: Offset(78, 92),
    FaultFamily.idle: Offset(112, 112),
    FaultFamily.fuel: Offset(338, 110),
  };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 430, size.height / 200);
    final body = Path()
      ..moveTo(18, 142)
      ..cubicTo(14, 126, 17, 106, 30, 99)
      ..cubicTo(60, 86, 98, 80, 134, 77)
      ..cubicTo(162, 54, 190, 40, 222, 38)
      ..cubicTo(268, 35, 304, 43, 340, 74)
      ..cubicTo(364, 76, 392, 80, 404, 87)
      ..cubicTo(415, 100, 417, 124, 411, 142)
      ..lineTo(366, 146)
      ..arcToPoint(
        const Offset(300, 146),
        radius: const Radius.circular(33),
        clockwise: false,
      )
      ..lineTo(128, 148)
      ..arcToPoint(
        const Offset(62, 148),
        radius: const Radius.circular(33),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF3D6877), Color(0xFF23424F)],
        ).createShader(const Rect.fromLTWH(0, 38, 430, 110)),
    );
    final glass = Paint()..color = AppColors.surfaceDeep;
    canvas
      ..drawPath(
        Path()
          ..moveTo(156, 77)
          ..cubicTo(176, 59, 198, 49, 224, 48)
          ..lineTo(232, 78)
          ..close(),
        glass,
      )
      ..drawPath(
        Path()
          ..moveTo(233, 48)
          ..cubicTo(268, 46, 292, 53, 318, 75)
          ..lineTo(242, 78)
          ..close(),
        glass,
      );
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = AppColors.background;
    canvas
      ..drawLine(const Offset(237, 80), const Offset(240, 143), seam)
      ..drawLine(const Offset(150, 80), const Offset(148, 143), seam)
      ..drawLine(const Offset(256, 92), const Offset(272, 92), seam);
    for (final x in [95.0, 333.0]) {
      final hub = Offset(x, 150);
      canvas
        ..drawCircle(hub, 27, Paint()..color = const Color(0xFF0C181F))
        ..drawCircle(hub, 16, Paint()..color = const Color(0xFF5B7F8C))
        ..drawCircle(hub, 5, Paint()..color = const Color(0xFF0C181F));
    }
    canvas.drawLine(
      const Offset(8, 178),
      const Offset(422, 178),
      Paint()
        ..color = AppColors.border
        ..strokeWidth = 1.5,
    );
    for (final h in health) {
      final at = _spots[h.family]!;
      final color = stateColor(h.state);
      if (h.state == HealthState.attention) {
        canvas.drawCircle(
          at,
          19,
          Paint()..color = color.withValues(alpha: .28),
        );
      }
      canvas
        ..drawCircle(at, 10, Paint()..color = AppColors.surfaceDeep)
        ..drawCircle(at, 7, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_CarPainter old) => old.health != health;
}
