import 'package:flutter/material.dart';

/// Runs [builder] from 0 to 1 once, when it first appears. Skips straight to
/// the end for people who turned animations off on their phone.
class Reveal extends StatelessWidget {
  const Reveal({
    super.key,
    required this.builder,
    this.duration = const Duration(milliseconds: 900),
    this.curve = Curves.easeOutCubic,
  });

  final Widget Function(BuildContext context, double t) builder;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: motionTime(context, duration),
    curve: curve,
    builder: (context, t, _) => builder(context, t),
  );
}

Duration motionTime(BuildContext context, Duration normal) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;
