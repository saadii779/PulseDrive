import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Centred placeholder used by screens that have no data yet.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.footnote,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? footnote;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 36,
              backgroundColor: AppColors.mint,
              child: Icon(icon, size: 36, color: AppColors.teal),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: AppColors.slate),
            ),
            if (footnote != null) ...[
              const SizedBox(height: 16),
              Text(
                footnote!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: AppColors.slate),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
