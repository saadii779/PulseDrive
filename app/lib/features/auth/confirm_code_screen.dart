import 'package:flutter/material.dart';

import 'auth_gate.dart';
import 'auth_widgets.dart';

/// Enter the 6-digit code from the sign-up email.
class ConfirmCodeScreen extends StatefulWidget {
  const ConfirmCodeScreen({super.key, required this.email});

  final String email;

  @override
  State<ConfirmCodeScreen> createState() => _ConfirmCodeScreenState();
}

class _ConfirmCodeScreenState extends State<ConfirmCodeScreen> with AuthForm {
  final _code = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final auth = AuthScope.read(context);
    final ok = await submit(
      () => auth.confirmSignUp(email: widget.email, code: _code.text),
    );
    if (ok && mounted) backToStart(context);
  }

  Future<void> _resend() async {
    final auth = AuthScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    final failure = await runAuthStep(
      () => auth.resendSignUpCode(widget.email),
    );
    if (mounted) setState(() => _sending = false);
    messenger.showSnackBar(
      SnackBar(content: Text(failure?.message ?? 'New code sent.')),
    );
  }

  @override
  Widget build(BuildContext context) => AuthPage(
    title: 'Check your email',
    subtitle:
        'We sent a 6-digit code to ${widget.email}. '
        'If you do not see it, look in spam.',
    children: [
      Form(
        key: form,
        child: CodeField(controller: _code, onSubmitted: _confirm),
      ),
      AuthError(error),
      const SizedBox(height: 24),
      BusyButton(label: 'Confirm', busy: busy, onPressed: _confirm),
      const SizedBox(height: 8),
      TextButton(
        style: authLinkStyle(),
        onPressed: _sending ? null : _resend,
        child: const Text('Send a new code'),
      ),
    ],
  );
}
