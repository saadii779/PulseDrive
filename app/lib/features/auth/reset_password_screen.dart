import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/auth/auth_service.dart';
import 'auth_widgets.dart';

/// Forgotten password: email a code, then set a new password (E10-US5).
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, this.email = ''});

  final String email;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _codeSent = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _code, _password, _repeat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function(AuthService auth) step) async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = context.read<AuthService>();
    final failure = await runAuthStep(() => step(auth));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure?.message;
    });
    if (failure != null) return;
    if (_codeSent) {
      backToStart(context);
    } else {
      setState(() => _codeSent = true);
    }
  }

  void _sendCode() => _run((auth) => auth.sendPasswordReset(_email.text));

  void _setPassword() => _run(
    (auth) => auth.resetPassword(
      email: _email.text,
      code: _code.text,
      newPassword: _password.text,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Reset password',
      children: [
        Text(
          _codeSent
              ? 'If ${_email.text.trim()} has an account, a 6-digit code is on '
                    'its way. Enter it with your new password.'
              : 'Enter your account email. We will send you a 6-digit code.',
        ),
        const SizedBox(height: 16),
        Form(
          key: _form,
          child: Column(
            children: [
              EmailField(controller: _email, enabled: !_codeSent),
              if (_codeSent) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  autofillHints: const [AutofillHints.oneTimeCode],
                  decoration: const InputDecoration(labelText: 'Code'),
                  validator: AuthRules.code,
                ),
                const SizedBox(height: 12),
                PasswordField(controller: _password, label: 'New password'),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _repeat,
                  label: 'Repeat new password',
                  validator: (v) =>
                      v == _password.text ? null : 'Passwords do not match',
                  textInputAction: TextInputAction.done,
                  onSubmitted: _setPassword,
                ),
              ],
            ],
          ),
        ),
        AuthError(_error),
        const SizedBox(height: 20),
        _codeSent
            ? BusyButton(
                label: 'Set new password',
                busy: _busy,
                onPressed: _setPassword,
              )
            : BusyButton(label: 'Send code', busy: _busy, onPressed: _sendCode),
        if (_codeSent)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _codeSent = false;
                    _error = null;
                  }),
            child: const Text('Use a different email'),
          ),
      ],
    );
  }
}
