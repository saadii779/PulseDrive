import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../models/health.dart';

/// Shows a text in the chosen language, right to left for Urdu.
class BiText extends StatelessWidget {
  const BiText(this.text, {super.key, this.style});
  final Bi text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final language = AppScope.of(context).language;
    final urdu = language == AppLanguage.urdu;
    final base = DefaultTextStyle.of(context).style.merge(style);
    return Text(
      text.of(language),
      textDirection: urdu ? TextDirection.rtl : TextDirection.ltr,
      locale: urdu ? const Locale('ur') : null,
      // Urdu letters need more room above and below than Latin ones.
      style: urdu ? base.copyWith(height: 1.75, letterSpacing: 0) : base,
    );
  }
}
