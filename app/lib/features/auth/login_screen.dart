import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../services/auth/auth_service.dart';
import 'auth_widgets.dart';
import 'confirm_code_screen.dart';
import 'register_screen.dart';
import 'reset_password_screen.dart';

/// First screen when accounts are on and nobody is logged in (E10-US1).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = context.read<AuthService>();
    final email = _email.text.trim();
    final failure = await runAuthStep(
      () => auth.signIn(email: email, password: _password.text),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure?.message;
    });
    if (failure?.needsConfirmation ?? false) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ConfirmCodeScreen(email: email),
        ),
      );
    }
  }

  void _open(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Log in',
      showBack: false,
      children: [
        const Text(
          'PulseDrive',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: AppColors.teal,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Log in to keep your cars and trips with your account.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.slate),
        ),
        const SizedBox(height: 28),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
                EmailField(controller: _email),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _password,
                  label: 'Password',
                  // Old accounts may predate the length rule: only ask for one.
                  validator: (v) =>
                      (v ?? '').isEmpty ? 'Enter your password' : null,
                  textInputAction: TextInputAction.done,
                  onSubmitted: _submit,
                ),
              ],
            ),
          ),
        ),
        AuthError(_error),
        const SizedBox(height: 20),
        BusyButton(label: 'Log in', busy: _busy, onPressed: _submit),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () =>
              _open(ResetPasswordScreen(email: _email.text.trim())),
          child: const Text('Forgot password?'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => _open(const RegisterScreen()),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
          child: const Text('Create account'),
        ),
      ],
    );
  }
}
