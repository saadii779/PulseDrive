import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// A tappable or plain surface.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    this.outline = AppColors.border,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color outline;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: BorderSide(color: outline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}
