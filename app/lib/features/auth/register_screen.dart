import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../services/auth/auth_service.dart';
import 'auth_widgets.dart';
import 'confirm_code_screen.dart';

/// Create an account with email and password (E10-US1).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_email, _password, _repeat]) {
      c.dispose();
    }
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
    var needsCode = false;
    final failure = await runAuthStep(() async {
      needsCode = await auth.signUp(email: email, password: _password.text);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure?.message;
    });
    if (failure != null) return;
    if (needsCode) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ConfirmCodeScreen(email: email),
        ),
      );
    } else {
      backToStart(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Create account',
      children: [
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              children: [
                EmailField(controller: _email),
                const SizedBox(height: 12),
                PasswordField(controller: _password, label: 'Password'),
                const SizedBox(height: 12),
                PasswordField(
                  controller: _repeat,
                  label: 'Repeat password',
                  validator: (v) =>
                      v == _password.text ? null : 'Passwords do not match',
                  textInputAction: TextInputAction.done,
                  onSubmitted: _submit,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'At least ${AuthRules.minPasswordLength} characters. '
          'We will email you a 6-digit code to confirm.',
          style: TextStyle(fontSize: 13),
        ),
        AuthError(_error),
        const SizedBox(height: 20),
        BusyButton(label: 'Create account', busy: _busy, onPressed: _submit),
      ],
    );
  }
}
