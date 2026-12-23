import 'package:flutter/material.dart';

import 'auth_gate.dart';
import 'auth_widgets.dart';

/// Forgotten password: email a code, then set a new password (E10-US5).
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, this.email = ''});

  final String email;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen>
    with AuthForm {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _codeSent = false;

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _sendCode() async {
    final auth = AuthScope.read(context);
    final ok = await submit(() => auth.sendPasswordReset(_email.text.trim()));
    if (ok) setState(() => _codeSent = true);
  }

  Future<void> _setPassword() async {
    final auth = AuthScope.read(context);
    final ok = await submit(
      () => auth.resetPassword(
        email: _email.text.trim(),
        code: _code.text,
        newPassword: _password.text,
      ),
    );
    if (ok && mounted) backToStart(context);
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    title: 'Reset password',
    subtitle: _codeSent
        ? 'If ${_email.text.trim()} has an account, a 6-digit code is on its '
              'way. Enter it with your new password.'
        : 'Enter your account email. We will send you a 6-digit code.',
    children: [
      Form(
        key: form,
        child: Column(
          children: [
            EmailField(controller: _email, enabled: !_codeSent),
            if (_codeSent) ...[
              const SizedBox(height: 16),
              CodeField(controller: _code),
              const SizedBox(height: 16),
              PasswordField(controller: _password, label: 'New password'),
              const SizedBox(height: 16),
              PasswordField(
                controller: _repeat,
                label: 'Repeat new password',
                validator: (v) =>
                    v == _password.text ? null : 'Passwords do not match',
                onSubmitted: _setPassword,
              ),
            ],
          ],
        ),
      ),
      AuthError(error),
      const SizedBox(height: 24),
      _codeSent
          ? BusyButton(
              label: 'Set new password',
              busy: busy,
              onPressed: _setPassword,
            )
          : BusyButton(label: 'Send code', busy: busy, onPressed: _sendCode),
      if (_codeSent)
        TextButton(
          style: authLinkStyle(),
          onPressed: busy
              ? null
              : () => setState(() {
                  _codeSent = false;
                  error = null;
                }),
          child: const Text('Use a different email'),
        ),
    ],
  );
}
