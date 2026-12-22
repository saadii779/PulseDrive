import 'package:flutter/material.dart';

abstract final class AppColors {
  static const background = Color(0xFFEAF4EE);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceHigh = Color(0xFFD3E9DC);
  static const track = Color(0xFFC6DFD1);
  static const border = Color(0xFFCFE2D7);
  static const borderLight = Color(0xFF9CBBAA);

  static const primary = Color(0xFF0A7A4C);
  static const normal = primary;

  /// Still learning: neither good nor bad.
  static const learning = Color(0xFF7D9C8C);

  /// For lines and shapes. Text needs [warningText], which is dark enough.
  static const warning = Color(0xFFEC5B1F);
  static const warningText = Color(0xFFB0360D);
  static const danger = Color(0xFFB3261E);

  static const text = Color(0xFF0D2A1E);
  static const textSoft = Color(0xFF335A48);
  static const textFaint = Color(0xFF496B5A);
}
