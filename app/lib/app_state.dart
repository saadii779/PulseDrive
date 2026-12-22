import 'package:flutter/widgets.dart';

import 'models/health.dart';

/// OBD-II does not report the AC, so it stays unknown until someone taps it.
enum AcState { unknown, off, on }

class AppState extends ChangeNotifier {
  AppLanguage _language = AppLanguage.english;
  AcState _ac = AcState.unknown;

  AppLanguage get language => _language;
  AcState get ac => _ac;

  set language(AppLanguage value) {
    _language = value;
    notifyListeners();
  }

  set ac(AcState value) {
    _ac = value;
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
