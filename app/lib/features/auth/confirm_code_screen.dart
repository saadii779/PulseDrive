import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../services/auth/auth_service.dart';
import 'auth_widgets.dart';

/// Enter the 6-digit code from the sign-up email.
class ConfirmCodeScreen extends StatefulWidget {
  const ConfirmCodeScreen({super.key, required this.email});

  final String email;

  @override
  State<ConfirmCodeScreen> createState() => _ConfirmCodeScreenState();
}

class _ConfirmCodeScreenState extends State<ConfirmCodeScreen> {
  final _form = GlobalKey<FormState>();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = context.read<AuthService>();
    final failure = await runAuthStep(
      () => auth.confirmSignUp(email: widget.email, code: _code.text),
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = failure?.message;
    });
    if (failure == null) backToStart(context);
  }

  Future<void> _resend() async {
    final auth = context.read<AuthService>();
    final messenger = ScaffoldMessenger.of(context);
    final failure = await runAuthStep(
      () => auth.resendSignUpCode(widget.email),
    );
    messenger.showSnackBar(
      SnackBar(content: Text(failure?.message ?? 'New code sent.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthPage(
      title: 'Confirm email',
      children: [
        Text('We sent a 6-digit code to ${widget.email}.'),
        const SizedBox(height: 16),
        Form(
          key: _form,
          child: TextFormField(
            controller: _code,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            autofillHints: const [AutofillHints.oneTimeCode],
            decoration: const InputDecoration(labelText: 'Code'),
            validator: AuthRules.code,
            onFieldSubmitted: (_) => _confirm(),
          ),
        ),
        AuthError(_error),
        const SizedBox(height: 20),
        BusyButton(label: 'Confirm', busy: _busy, onPressed: _confirm),
        const SizedBox(height: 8),
        TextButton(onPressed: _resend, child: const Text('Send a new code')),
      ],
    );
  }
}
