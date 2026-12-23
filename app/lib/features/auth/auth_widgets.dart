// The layout (brand above a rounded panel, filled fields with an icon) is
// adapted from AutoPulseAI (github.com/Arslan30000/autoPulse-mobile),
// lib/screens/auth/login_screen.dart, used with credit.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/car_photo.dart';
import '../../core/widgets/motion.dart';
import '../../services/auth/auth_service.dart';

/// Common layout of the account screens: the brand, the car, then a white panel that
/// reaches the bottom of the screen and scrolls when the keyboard is open.
class AuthPage extends StatelessWidget {
  const AuthPage({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.showBack = true,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final insets = MediaQuery.paddingOf(context);
    return Scaffold(
      // The panel's colour, so it reaches the bottom of a tall screen.
      backgroundColor: AppColors.surface,
      body: Column(
        children: [
          // Keeps the status bar readable while the form scrolls under it.
          Container(height: insets.top, color: AppColors.background),
          Expanded(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: ColoredBox(
                color: AppColors.background,
                child: Column(
                  children: [
                    Stack(
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            24,
                            28,
                            24,
                            showBack ? 28 : 18,
                          ),
                          child: Center(
                            child: Column(
                              children: [
                                const BrandMark(),
                                if (!showBack && _hasRoomForCar(context)) ...[
                                  const SizedBox(height: 14),
                                  const CarPhoto(width: 280),
                                ],
                              ],
                            ),
                          ),
                        ),
                        if (showBack)
                          const Positioned(
                            left: 4,
                            top: 4,
                            child: BackButton(),
                          ),
                      ],
                    ),
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        24,
                        28,
                        24,
                        24 + insets.bottom,
                      ),
                      decoration: const BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(36),
                        ),
                      ),
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(title, style: text.headlineSmall),
                            if (subtitle != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                subtitle!,
                                style: text.bodyMedium!.copyWith(
                                  color: AppColors.text,
                                ),
                              ),
                            ],
                            const SizedBox(height: 24),
                            ...children,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The app name with a pulse line under it.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key});

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'PulseDrive',
        style: Theme.of(context).textTheme.headlineSmall!
            .copyWith(fontSize: 34, letterSpacing: -1),
      ),
      const SizedBox(height: 6),
      ExcludeSemantics(
        child: Reveal(
          duration: const Duration(milliseconds: 1300),
          curve: Curves.easeInOut,
          builder: (_, t) =>
              CustomPaint(size: const Size(176, 34), painter: _PulsePainter(t)),
        ),
      ),
    ],
  );
}

class _PulsePainter extends CustomPainter {
  const _PulsePainter(this.t);

  /// How much of the trace is drawn, 0 to 1.
  final double t;

  /// Points of the trace, as fractions of the width and height.
  static const _trace = [
    Offset(0, .6),
    Offset(.34, .6),
    Offset(.40, .42),
    Offset(.45, .6),
    Offset(.50, 0),
    Offset(.56, 1),
    Offset(.61, .6),
    Offset(1, .6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(
      Rect.fromLTRB(-3, -3, (size.width + 6) * t - 3, size.height + 3),
    );
    canvas.drawPath(
      Path()..addPolygon([
        for (final p in _trace) Offset(p.dx * size.width, p.dy * size.height),
      ], false),
      Paint()
        ..color = AppColors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t;
}

/// Why a step failed, on a tinted strip.
class AuthError extends StatelessWidget {
  const AuthError(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.danger,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message!,
                style: Theme.of(context).textTheme.bodyMedium!
                    .copyWith(color: AppColors.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The main button of a form. Shows a spinner and ignores taps while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => PressScale(
    enabled: !busy,
    child: FilledButton(
      onPressed: busy ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.surface,
      ),
      child: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.text,
              ),
            )
          : Text(label),
    ),
  );
}

ButtonStyle authLinkStyle() =>
    TextButton.styleFrom(foregroundColor: AppColors.primary);

InputDecoration _decoration(String label, IconData icon, {Widget? suffix}) {
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: AppColors.textSoft),
    floatingLabelStyle: const TextStyle(color: AppColors.text),
    filled: true,
    fillColor: AppColors.background,
    prefixIcon: Icon(icon, color: AppColors.textSoft),
    suffixIcon: suffix,
    errorStyle: const TextStyle(color: AppColors.danger, fontSize: 13),
    errorMaxLines: 2,
    enabledBorder: border(Colors.transparent),
    disabledBorder: border(Colors.transparent),
    focusedBorder: border(AppColors.primary, 1.5),
    errorBorder: border(AppColors.danger),
    focusedErrorBorder: border(AppColors.danger, 1.5),
  );
}

class EmailField extends StatelessWidget {
  const EmailField({super.key, required this.controller, this.enabled = true});

  final TextEditingController controller;
  final bool enabled;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.emailAddress,
    autocorrect: false,
    textInputAction: TextInputAction.next,
    autofillHints: const [AutofillHints.email],
    decoration: _decoration('Email', Icons.alternate_email_rounded),
    validator: AuthRules.email,
  );
}

/// The six-digit code from an email.
class CodeField extends StatelessWidget {
  const CodeField({super.key, required this.controller, this.onSubmitted});

  final TextEditingController controller;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    textInputAction: onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    autofillHints: const [AutofillHints.oneTimeCode],
    decoration: _decoration('6-digit code', Icons.pin_outlined),
    validator: AuthRules.code,
    onFieldSubmitted: (_) => onSubmitted?.call(),
  );
}

/// Password field with a show/hide eye.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.isNew = true,
    this.validator = AuthRules.password,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;

  /// Lets the phone's password manager offer to save, not only to fill.
  final bool isNew;
  final FormFieldValidator<String> validator;
  final VoidCallback? onSubmitted;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    obscureText: _hidden,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    onFieldSubmitted: (_) => widget.onSubmitted?.call(),
    autofillHints: [
      widget.isNew ? AutofillHints.newPassword : AutofillHints.password,
    ],
    decoration: _decoration(
      widget.label,
      Icons.lock_outline_rounded,
      suffix: IconButton(
        tooltip: _hidden ? 'Show password' : 'Hide password',
        color: AppColors.textSoft,
        icon: Icon(
          _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        ),
        onPressed: () => setState(() => _hidden = !_hidden),
      ),
    ),
    validator: widget.validator,
  );
}

/// Runs an auth step, turning failures into a message. Returns the failure,
/// or null when the step worked.
Future<AuthFailure?> runAuthStep(Future<void> Function() step) async {
  try {
    await step();
    return null;
  } on AuthFailure catch (e) {
    return e;
  } catch (_) {
    return const AuthFailure('Something went wrong. Try again.');
  }
}

/// The busy flag and error message every account form needs.
mixin AuthForm<T extends StatefulWidget> on State<T> {
  final form = GlobalKey<FormState>();
  bool busy = false;
  String? error;

  /// Checks the form, runs [step] and shows its failure. Returns false when
  /// the form was not valid or the screen is gone.
  Future<bool> submit(
    Future<void> Function() step, {
    void Function(AuthFailure failure)? onFailure,
  }) async {
    if (busy || !form.currentState!.validate()) return false;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    final failure = await runAuthStep(step);
    if (!mounted) return false;
    setState(() {
      busy = false;
      error = failure?.message;
    });
    if (failure != null) onFailure?.call(failure);
    return failure == null;
  }
}

/// After a log-in the gate shows the home screen; drop the account screens that
/// were pushed on top of it.
void backToStart(BuildContext context) =>
    Navigator.of(context).popUntil((route) => route.isFirst);

/// Short phones and large text need the space for the form itself.
bool _hasRoomForCar(BuildContext context) =>
    MediaQuery.sizeOf(context).height /
        MediaQuery.textScalerOf(context).scale(1) >=
    720;
