import 'package:flutter/material.dart';

/// How a trip was split between driving states: (words, colour, time).
class StateBar extends StatelessWidget {
  const StateBar(this.parts, {super.key});
  final List<(String, Color, int)> parts;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(
        child: Row(
          spacing: 3,
          children: [
            for (final (_, color, time) in parts)
              Expanded(
                flex: time,
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          for (final (words, color, _) in parts)
            Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(Icons.circle, size: 9, color: color),
                    ),
                  ),
                  TextSpan(text: words),
                ],
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    ],
  );
}
