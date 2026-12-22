import 'package:flutter/widgets.dart';

import '../app_state.dart';
import '../services/session/drive_session.dart';
import 'app_services.dart';

/// Gives every screen the app's services. A screen that calls [of] rebuilds when
/// the car, the connection state or the trip changes, but not on every reading;
/// for readings, listen to `services.obd`.
class ServicesScope extends InheritedNotifier<DriveSession> {
  ServicesScope({super.key, required this.services, required super.child})
    : super(notifier: services.session);

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServicesScope>()!.services;

  /// For button handlers, which only need to call it.
  static AppServices read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ServicesScope>()!.services;
}

/// Whether screens show made-up sample data: until a car is added, or when
/// someone asked for it in Profile. Never mixed with real readings.
bool showsSample(BuildContext context) =>
    AppScope.of(context).sample ??
    ServicesScope.of(context).session.selected == null;
