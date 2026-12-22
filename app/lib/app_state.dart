import 'package:flutter/widgets.dart';

import 'models/health.dart';

class AppState extends ChangeNotifier {
  AppLanguage _language = AppLanguage.english;

  bool? _sample;

  /// Asked for in Profile; null follows whether a car has been added.
  bool? get sample => _sample;
  set sample(bool? value) {
    if (value == _sample) return;
    _sample = value;
    notifyListeners();
  }

  AppLanguage get language => _language;

  set language(AppLanguage value) {
    _language = value;
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState super.notifier,
    required super.child,
  });

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
