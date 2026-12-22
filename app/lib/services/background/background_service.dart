import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The Android foreground service that keeps PulseDrive running with the screen
/// locked while the adapter is connected (design doc, section 2).
abstract interface class BackgroundService {
  /// Must be called while the app is in front: Android 12+ refuses to start a
  /// foreground service from the background.
  Future<void> start(String text);
  Future<void> update(String text);
  Future<void> stop();
  Future<bool> notificationsAllowed();
  Future<bool> requestNotifications();

  /// True when Android battery optimisation will not stop the app.
  Future<bool> batteryUnrestricted();
  Future<void> requestBatteryUnrestricted();
}

class AndroidBackgroundService implements BackgroundService {
  /// [androidOnly] false is for tests, which run on the build machine.
  const AndroidBackgroundService({this.androidOnly = true});

  final bool androidOnly;
  static const _channel = MethodChannel('pulsedrive/service');

  bool get _active => !androidOnly || (!kIsWeb && Platform.isAndroid);

  Future<T?> _call<T>(String method, [Map<String, Object?>? arguments]) async {
    if (!_active) return null;
    return _channel.invokeMethod<T>(method, arguments);
  }

  @override
  Future<void> start(String text) => _call<void>('start', {'text': text});

  @override
  Future<void> update(String text) => _call<void>('update', {'text': text});

  @override
  Future<void> stop() => _call<void>('stop');

  @override
  Future<bool> notificationsAllowed() async =>
      await _call<bool>('notificationsAllowed') ?? true;

  @override
  Future<bool> requestNotifications() async =>
      await _call<bool>('requestNotifications') ?? true;

  @override
  Future<bool> batteryUnrestricted() async =>
      await _call<bool>('batteryUnrestricted') ?? true;

  @override
  Future<void> requestBatteryUnrestricted() =>
      _call<void>('requestBatteryUnrestricted');
}
