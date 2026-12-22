import 'package:flutter/widgets.dart';

import '../../core/widgets/motion.dart';
import '../../services/auth/auth_service.dart';
import 'login_screen.dart';

/// Gives every screen the [AuthService].
class AuthScope extends InheritedNotifier<AuthService> {
  const AuthScope({
    super.key,
    required AuthService super.notifier,
    required super.child,
  });

  /// Rebuilds the caller when someone logs in or out.
  static AuthService of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AuthScope>()!.notifier!;

  /// For button handlers, which only need to call it.
  static AuthService read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AuthScope>()!.notifier!;
}

/// Shows [child] to a logged-in user and the login screen to everyone else.
/// A build without Supabase keys has no accounts, so it always shows [child].
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final open = !auth.isConfigured || auth.user != null;
    return ScreenSwitcher(child: open ? child : const LoginScreen());
  }
}
