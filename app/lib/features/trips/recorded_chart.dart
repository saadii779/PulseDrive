import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/quality/plot_points.dart';
import '../../services/quality/reading_quality.dart';

/// What one chart draws. Every point is a real reading (see plot_points.dart).
class ChartData {
  final List<List<PlotPoint>> segments;
  final List<PlotPoint> marks;
  final DateTime from;
  final DateTime to;
  final List<(DateTime, String)> acChanges;
  final List<(DateTime, DateTime)> gaps;
  final String unit;
  const ChartData({
    required this.segments,
    required this.marks,
    required this.from,
    required this.to,
    required this.acChanges,
    required this.gaps,
    required this.unit,
  });

  int get pointCount => segments.fold(0, (n, g) => n + g.length);
}

/// A line per unbroken run of readings: orange dots on suspicious readings, red
/// ticks for "no data" and invalid ones, grey bands for Bluetooth gaps and
/// vertical lines where the AC was switched.
class SignalChartPainter extends CustomPainter {
  final ChartData data;
  SignalChartPainter(this.data);

  static const _left = 44.0, _bottom = 14.0, _top = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Rect.fromLTRB(
      _left,
      _top,
      size.width - 4,
      size.height - _bottom,
    );
    final span = math.max(1, data.to.difference(data.from).inMicroseconds);
    double x(DateTime t) =>
        plot.left + plot.width * t.difference(data.from).inMicroseconds / span;

    // The scale follows the good readings; a suspicious one (say −40 °C) is drawn
    // pinned to the edge, so one sensor error cannot flatten the real curve.
    final good = [
      for (final g in data.segments)
        for (final p in g)
          if (p.mark != ReadingMark.suspicious) p.value,
    ];
    final values = good.isNotEmpty
        ? good
        : [
            for (final g in data.segments)
              for (final p in g) p.value,
          ];
    var low = values.isEmpty ? 0.0 : values.reduce(math.min);
    var high = values.isEmpty ? 1.0 : values.reduce(math.max);
    if (high - low < 1e-9) {
      low -= 1;
      high += 1;
    }
    final pad = (high - low) * 0.08;
    low -= pad;
    high += pad;
    double y(double v) => (plot.bottom - plot.height * (v - low) / (high - low))
        .clamp(plot.top, plot.bottom);

    final grid = Paint()
      ..color = AppColors.textSoft.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final v = low + (high - low) * f;
      final yy = y(v);
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), grid);
      _label(
        canvas,
        v.toStringAsFixed(v.abs() >= 100 ? 0 : 1),
        Offset(2, yy - 6),
      );
    }

    final gapPaint = Paint()
      ..color = AppColors.textSoft.withValues(alpha: 0.12);
    for (final (a, b) in data.gaps) {
      if (b.isBefore(data.from) || a.isAfter(data.to)) continue;
      final l = x(a.isBefore(data.from) ? data.from : a);
      final r = x(b.isAfter(data.to) ? data.to : b);
      canvas.drawRect(Rect.fromLTRB(l, plot.top, r, plot.bottom), gapPaint);
    }

    for (final (at, value) in data.acChanges) {
      if (at.isBefore(data.from) || at.isAfter(data.to)) continue;
      final xx = x(at);
      canvas.drawLine(
        Offset(xx, plot.top),
        Offset(xx, plot.bottom),
        Paint()
          ..color = (value == 'on' ? AppColors.primary : AppColors.textSoft)
              .withValues(alpha: 0.6)
          ..strokeWidth = 1.5,
      );
      _label(canvas, 'AC $value', Offset(xx + 2, plot.top));
    }

    final line = Paint()
      ..color = AppColors.text
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final showDots = data.pointCount <= drawEveryReadingUpTo;
    for (final g in data.segments) {
      final path = Path()..moveTo(x(g.first.at), y(g.first.value));
      for (final p in g.skip(1)) {
        path.lineTo(x(p.at), y(p.value));
      }
      canvas.drawPath(path, line);
      if (showDots || g.length == 1) {
        for (final p in g) {
          canvas.drawCircle(
            Offset(x(p.at), y(p.value)),
            1.8,
            Paint()..color = AppColors.text,
          );
        }
      }
    }

    final suspicious = Paint()..color = AppColors.warning;
    for (final g in data.segments) {
      for (final p in g) {
        if (p.mark == ReadingMark.suspicious) {
          canvas.drawCircle(Offset(x(p.at), y(p.value)), 4.5, suspicious);
        }
      }
    }

    final miss = Paint()
      ..color = AppColors.danger
      ..strokeWidth = 2;
    for (final p in data.marks) {
      final xx = x(p.at);
      canvas.drawLine(
        Offset(xx, plot.bottom),
        Offset(xx, plot.bottom + 8),
        miss,
      );
    }

    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      Paint()..color = AppColors.textSoft.withValues(alpha: 0.5),
    );
  }

  void _label(Canvas canvas, String text, Offset at) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 11,
          fontFamily: 'Inter',
          color: AppColors.textSoft,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 80);
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(SignalChartPainter old) => old.data != data;
}
