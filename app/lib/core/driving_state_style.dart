import 'package:flutter/material.dart';

import '../services/driving/driving_state.dart';
import 'theme/app_colors.dart';

/// One colour per driving state, shared by the trip summary and the graphs.
Color drivingStateColor(DrivingState s) => switch (s) {
  DrivingState.idling => AppColors.borderLight,
  DrivingState.cityCruising => AppColors.primary,
  DrivingState.highwayCruising => const Color(0xFF2F6FD6),
  DrivingState.accelerating => const Color(0xFFE0A100),
  DrivingState.aggressiveAcceleration => AppColors.warning,
  DrivingState.decelerating => const Color(0xFF7B4FC9),
  DrivingState.heavyLoad => AppColors.warningText,
  DrivingState.engineOff => AppColors.text,
  _ => AppColors.track,
};
