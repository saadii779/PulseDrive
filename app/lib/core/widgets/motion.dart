import 'dart:math' as math;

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

/// Passes the target slightly and comes back, like a real gauge needle.
class NeedleCurve extends Curve {
  const NeedleCurve();

  @override
  double transformInternal(double t) =>
      1 - math.pow(1 - t, 4) * math.cos(t * 1.5 * math.pi);
}

/// Shrinks [child] a little while a finger is on it.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: widget.enabled ? (_) => _set(true) : null,
    onPointerUp: (_) => _set(false),
    onPointerCancel: (_) => _set(false),
    child: AnimatedScale(
      scale: _down && widget.enabled ? .97 : 1,
      duration: motionTime(context, const Duration(milliseconds: 130)),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

/// Changes between whole screens: the new one fades in and moves a short way
/// from the side that [forward] names. The old one leaves at once, so only one
/// screen is ever built and drawn.
class ScreenSwitcher extends StatefulWidget {
  const ScreenSwitcher({super.key, required this.child, this.forward = true});
  final Widget child;
  final bool forward;

  @override
  State<ScreenSwitcher> createState() => _ScreenSwitcherState();
}

class _ScreenSwitcherState extends State<ScreenSwitcher> {
  /// The first screen is simply there; only changes move.
  bool _changed = false;

  @override
  void didUpdateWidget(ScreenSwitcher old) {
    super.didUpdateWidget(old);
    if (old.child.runtimeType != widget.child.runtimeType) _changed = true;
  }

  @override
  Widget build(BuildContext context) => Reveal(
    key: ValueKey(widget.child.runtimeType),
    duration: _changed ? const Duration(milliseconds: 260) : Duration.zero,
    builder: (context, t) => Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset((1 - t) * (widget.forward ? 28 : -28), 0),
        child: widget.child,
      ),
    ),
  );
}
