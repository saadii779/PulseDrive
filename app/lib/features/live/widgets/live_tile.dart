import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../models/obd.dart';

/// One live reading with its age, so stale or missing values are never hidden.
class LiveTile extends StatelessWidget {
  const LiveTile({super.key, required this.parameter, this.sample});

  final ObdParameter parameter;
  final ObdSample? sample;

  static const staleAfter = Duration(seconds: 12);

  @override
  Widget build(BuildContext context) {
    final s = sample;
    final age = s == null ? null : DateTime.now().difference(s.receivedAt);
    final stale = age != null && age > staleAfter;
    final (value, note, noteColor) = _describe(s, age, stale);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              parameter.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.slate),
            ),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: parameter == ObdParameter.fuelSystem ? 15 : 24,
                  fontWeight: FontWeight.w800,
                  color: stale ? AppColors.slate : AppColors.ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(note, style: TextStyle(fontSize: 11, color: noteColor)),
          ],
        ),
      ),
    );
  }

  (String, String, Color) _describe(ObdSample? s, Duration? age, bool stale) {
    if (s == null) return ('–', 'Waiting…', AppColors.slate);
    final ago = '${age!.inSeconds}s ago';
    switch (s.status) {
      case ObdSampleStatus.noData:
        return ('–', 'No data · $ago', AppColors.amberDark);
      case ObdSampleStatus.invalid ||
          ObdSampleStatus.timeout ||
          ObdSampleStatus.unsupported:
        return ('–', 'Unreadable · $ago', AppColors.amberDark);
      case ObdSampleStatus.valid:
        final v = s.value!;
        final text = parameter == ObdParameter.fuelSystem
            ? fuelSystemLabel(v.round())
            : '${v.toStringAsFixed(parameter.decimals)} ${parameter.unit}';
        return (
          text,
          stale ? 'Stale · $ago' : ago,
          stale ? AppColors.amberDark : AppColors.slate,
        );
    }
  }
}
