import 'package:flutter/foundation.dart';

/// Which bottom tab is open, so one screen can send the user to another.
class ShellNavigation extends ChangeNotifier {
  static const home = 0, live = 1, trips = 2, alerts = 3, more = 4;
  int _index = home;
  int get index => _index;

  void go(int index) {
    if (index == _index) return;
    _index = index;
    notifyListeners();
  }
}
