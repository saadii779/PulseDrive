// Adapted from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/core/theme/app_theme.dart, used with credit.
import 'package:flutter/material.dart';

import 'app_colors.dart';

abstract final class AppTheme {
  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: 'Inter',
      scaffoldBackgroundColor: AppColors.background,
      colorScheme: const ColorScheme.light(
        surface: AppColors.surface,
        primary: AppColors.primary,
        secondary: AppColors.primary,
        secondaryContainer: AppColors.surfaceHigh,
        onSecondaryContainer: AppColors.text,
        error: AppColors.danger,
        onPrimary: AppColors.surface,
        onSurface: AppColors.text,
        onSurfaceVariant: AppColors.textSoft,
        outline: AppColors.borderLight,
      ),
    );
    return base.copyWith(
      textTheme: base.textTheme
          .apply(bodyColor: AppColors.text, displayColor: AppColors.text)
          .copyWith(
            headlineSmall: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 24,
              height: 1.2,
              fontWeight: FontWeight.w700,
              letterSpacing: -.4,
              color: AppColors.text,
            ),
            titleLarge: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 19,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
            titleMedium: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
            titleSmall: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              height: 1.3,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
            bodyMedium: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              height: 1.45,
              color: AppColors.textSoft,
            ),
            bodySmall: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 12.5,
              height: 1.4,
              color: AppColors.textFaint,
            ),
          ),
      // Android's own page change, over our green instead of white.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(
            fallbackColor: AppColors.background,
          ),
        },
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.background,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: 'Inter',
          fontSize: 21,
          fontWeight: FontWeight.w700,
          color: AppColors.text,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 52),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: AppColors.surface,
        indicatorColor: AppColors.surfaceHigh,
        height: 72,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        showDragHandle: true,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.border,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
