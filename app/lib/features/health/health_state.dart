import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../models/health.dart';

/// Dark enough for text and icons.
Color stateColor(HealthState state) => switch (state) {
  HealthState.learnt => AppColors.primary,
  HealthState.learning => AppColors.textSoft,
};
