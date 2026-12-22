import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'motion.dart';

/// The car, driving in from the right when the screen opens.
/// Photo credit: `assets/car/CREDIT.txt`, also shown in About.
class CarPhoto extends StatelessWidget {
  const CarPhoto({super.key, required this.width});

  static const asset = 'assets/car/civic.webp';
  static const _ratio = 1100 / 551;

  final double width;

  @override
  Widget build(BuildContext context) {
    final height = width / _ratio;
    final child = SizedBox(
      width: width,
      height: height,
      child: Stack(
        children: [
          Positioned(
            left: width * .1,
            bottom: height * .05,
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
          ),
          Image.asset(asset, width: width, height: height),
        ],
      ),
    );
    return ExcludeSemantics(
      child: Reveal(
        duration: const Duration(milliseconds: 1100),
        builder: (context, t) => Transform.translate(
          offset: Offset((1 - t) * MediaQuery.sizeOf(context).width, 0),
          child: child,
        ),
      ),
    );
  }
}
