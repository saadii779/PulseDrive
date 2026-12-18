import 'package:flutter/material.dart';

import '../services/driving/driving_state.dart';
import 'theme/app_colors.dart';

/// One colour and icon per driving state, shared by the Live card, the trip
/// summary and the graphs band.
Color stateColor(DrivingState s) => switch (s) {
  DrivingState.idling => const Color(0xFF8A97A6),
  DrivingState.cityCruising => AppColors.teal,
  DrivingState.highwayCruising => const Color(0xFF2F6FD6),
  DrivingState.accelerating => AppColors.amber,
  DrivingState.aggressiveAcceleration => AppColors.red,
  DrivingState.decelerating => const Color(0xFF7B4FC9),
  DrivingState.heavyLoad => AppColors.amberDark,
  DrivingState.engineOff => AppColors.navy,
  _ => const Color(0xFFCCD3DB),
};

IconData stateIcon(DrivingState s) => switch (s) {
  DrivingState.idling => Icons.pause_circle_outline,
  DrivingState.cityCruising => Icons.location_city,
  DrivingState.highwayCruising => Icons.add_road,
  DrivingState.accelerating => Icons.trending_up,
  DrivingState.aggressiveAcceleration => Icons.speed,
  DrivingState.decelerating => Icons.trending_down,
  DrivingState.heavyLoad => Icons.fitness_center,
  DrivingState.engineOff => Icons.power_settings_new,
  DrivingState.noData => Icons.signal_cellular_off,
  _ => Icons.hourglass_empty,
};

/// True for states a passenger can confirm (the car is actually being judged).
bool isJudged(DrivingState s) =>
    DrivingState.passengerChoices.contains(s) || s == DrivingState.engineOff;
