import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/auth/auth_service.dart';
import 'login_screen.dart';

/// Shows [child] (the home shell) to a logged-in user and the login screen to
/// everyone else. When the build has no Supabase keys it always shows [child].
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    if (!auth.isConfigured || auth.user != null) return child;
    return const LoginScreen();
  }
}
