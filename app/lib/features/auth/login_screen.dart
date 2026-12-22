// The Login/Register switch is adapted from AutoPulseAI
// (github.com/Arslan30000/autoPulse-mobile),
// lib/screens/auth/login_screen.dart, used with credit.
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../services/auth/auth_service.dart';
import 'auth_gate.dart';
import 'auth_widgets.dart';
import 'confirm_code_screen.dart';
import 'reset_password_screen.dart';

/// First screen when nobody is logged in: log in, or create an account
/// (E10-US1).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with AuthForm {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _register = false;

  @override
  void dispose() {
    for (final c in [_email, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  void _switchTo(bool register) {
    if (busy || register == _register) return;
    setState(() {
      _register = register;
      error = null;
      _repeat.clear();
    });
  }

  void _askForCode(String email) => Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => ConfirmCodeScreen(email: email)),
  );

  Future<void> _logIn() async {
    final auth = AuthScope.read(context);
    final email = _email.text.trim();
    await submit(
      () => auth.signIn(email: email, password: _password.text),
      onFailure: (failure) {
        if (failure.needsConfirmation) _askForCode(email);
      },
    );
  }

  Future<void> _createAccount() async {
    final auth = AuthScope.read(context);
    final email = _email.text.trim();
    var needsCode = false;
    final ok = await submit(() async {
      needsCode = await auth.signUp(email: email, password: _password.text);
    });
    if (!ok || !needsCode) return;
    // If they come back from the code screen, they already have an account.
    _switchTo(false);
    _askForCode(email);
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      showBack: false,
      title: _register ? 'Create your account' : 'Welcome back',
      subtitle: _register
          ? 'Your cars and trips will belong to this account.'
          : 'Log in to open your cars and trips.',
      children: [
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: .6),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(children: [_tab('Log in', false), _tab('Register', true)]),
        ),
        const SizedBox(height: 24),
        Form(
          key: form,
          child: AutofillGroup(
            child: Column(
              children: [
                // New keys, so old field errors do not carry over.
                EmailField(
                  key: ValueKey('email-$_register'),
                  controller: _email,
                ),
                const SizedBox(height: 16),
                PasswordField(
                  key: ValueKey('password-$_register'),
                  controller: _password,
                  label: 'Password',
                  isNew: _register,
                  // The length rule is for new passwords only.
                  validator: _register
                      ? AuthRules.password
                      : (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
                  onSubmitted: _register ? null : _logIn,
                ),
                if (_register) ...[
                  const SizedBox(height: 16),
                  PasswordField(
                    controller: _repeat,
                    label: 'Repeat password',
                    validator: (v) =>
                        v == _password.text ? null : 'Passwords do not match',
                    onSubmitted: _createAccount,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!_register)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              style: authLinkStyle(),
              onPressed: busy
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ResetPasswordScreen(email: _email.text.trim()),
                      ),
                    ),
              child: const Text('Forgot password?'),
            ),
          ),
        AuthError(error),
        const SizedBox(height: 16),
        BusyButton(
          label: _register ? 'Create account' : 'Log in',
          busy: busy,
          onPressed: _register ? _createAccount : _logIn,
        ),
      ],
    );
  }

  Widget _tab(String label, bool register) {
    final selected = register == _register;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: () => _switchTo(register),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? AppColors.tealSurface : null,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleMedium!.copyWith(
                color: selected ? AppColors.text : AppColors.textSoft,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
