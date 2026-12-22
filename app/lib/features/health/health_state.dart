import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/health.dart';

/// Dark enough for text and icons.
Color stateColor(HealthState state) => switch (state) {
  HealthState.normal => AppColors.normal,
  HealthState.attention => AppColors.warningText,
  HealthState.learning || HealthState.unchecked => AppColors.textSoft,
};

IconData stateIcon(HealthState state) => switch (state) {
  HealthState.normal => Icons.check_circle_rounded,
  HealthState.attention => Icons.warning_amber_rounded,
  HealthState.unchecked => Icons.remove_circle_outline_rounded,
  HealthState.learning => Icons.hourglass_bottom_rounded,
};
