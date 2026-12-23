import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/health.dart';
import '../../services/health/checks.dart';
import '../../services/health/learning.dart';
import '../../services/health/learning_service.dart';
import 'health_screen.dart';
import 'learning_view.dart';
import 'normal_explorer.dart';

Future<void> openHealthDetail(
  BuildContext context,
  FaultFamily family, {
  required bool sample,
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => HealthDetailScreen(family, sample: sample),
  ),
);

/// One family: this car's normal in the conditions the owner picks, or what is
/// still needed to learn it.
class HealthDetailScreen extends StatelessWidget {
  const HealthDetailScreen(this.family, {super.key, required this.sample});
  final FaultFamily family;
  final bool sample;

  @override
  Widget build(BuildContext context) {
    final service = ServicesScope.of(context).learning;
    return Scaffold(
      appBar: AppBar(title: BiText(family.label)),
      body: ListenableBuilder(
        listenable: service,
        builder: (context, _) {
          final text = Theme.of(context).textTheme;
          final car = sample ? null : service.learning;
          final health = sample
              ? SampleData.of(family)
              : familyView(car, family);
          final learnt = health.state == HealthState.learnt;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              if (sample) ...[
                Text('Sample data, not from a car', style: text.bodySmall),
                const SizedBox(height: 14),
              ],
              BiText(health.summary, style: text.headlineSmall),
              const SizedBox(height: 14),
              if (health.learning != null)
                Panel(child: LearningPanel(health.learning!)),
              for (final (conditions, value, name) in health.facts)
                _Fact(name: name, value: value, detail: conditions),
              if (car != null) ..._learnt(text, car),
              const SizedBox(height: 16),
              Text(
                learnt
                    ? 'This is what is usual for this car, not a check that the '
                          'car is healthy.'
                    : 'Only drives without an engine light, trouble codes or a '
                          'fault tag count.',
                style: text.bodyMedium,
              ),
              if (!sample) ...[
                const SizedBox(height: 24),
                _LearnAgain(service, family),
              ],
            ],
          );
        },
      ),
    );
  }

  List<Widget> _learnt(TextTheme text, CarLearning car) {
    final checks = [
      for (final c in car.checks.values)
        if (c.check.family == family) c,
    ];
    return [
      for (final c in checks)
        if (c.baseline != null) ...[
          BiText(c.check.label, style: text.titleLarge),
          const SizedBox(height: 10),
          // A new version may know other conditions, so the choice starts over.
          NormalExplorer(
            c.baseline!,
            key: ValueKey((c.check, c.baseline!.version)),
          ),
          const SizedBox(height: 20),
        ],
      for (final c in checks)
        if (c.normal != null)
          _Fact(
            name: c.check.label,
            value: '${c.check.format(c.normal!)} ${c.check.unit}',
            detail: Bi(
              '${c.check.format(c.range.$1)} to ${c.check.format(c.range.$2)} '
                  'over ${c.values.length} drives',
              '${ltr('${c.values.length}')} سفر میں '
                  '${ltr('${c.check.format(c.range.$1)} – '
                  '${c.check.format(c.range.$2)}')}',
            ),
          )
        else if (!c.check.perWindow)
          _Fact(
            name: c.check.label,
            value: 'Not learnt yet',
            detail: _missing(c),
          ),
    ];
  }

  static Bi _missing(CheckLearning c) => switch (c.check) {
    Check.resting => const Bi(
      'Needs the adapter awake before the engine starts, after four hours '
          'parked',
      'چار گھنٹے کھڑی رہنے کے بعد، انجن اسٹارٹ ہونے سے پہلے اڈاپٹر کا جاگنا ضروری ہے',
    ),
    Check.warmUp => const Bi(
      'Needs four drives that start with a cold engine, on three days',
      'تین دنوں میں چار ایسے سفر چاہییں جو ٹھنڈے انجن سے شروع ہوں',
    ),
    _ => const Bi(
      'Needs four drives of 5 km or more, on three days, and a car that '
          'reports its airflow',
      'تین دنوں میں 5 کلومیٹر سے لمبے چار سفر، اور ہوا کے بہاؤ کی ریڈنگ ضروری ہے',
    ),
  };
}

class _Fact extends StatelessWidget {
  const _Fact({required this.name, required this.value, required this.detail});
  final Bi name;
  final String value;
  final Bi detail;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BiText(name, style: text.bodyMedium),
            const SizedBox(height: 2),
            Text(value, style: text.titleLarge),
            const SizedBox(height: 2),
            BiText(detail, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}

/// After a repair the old normal may be wrong (E4-US6).
class _LearnAgain extends StatelessWidget {
  const _LearnAgain(this.service, this.family);
  final LearningService service;
  final FaultFamily family;

  Future<void> _ask(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Learn ${family.label.en.toLowerCase()} again?'),
        content: const Text(
          'Only drives from now on will count for it. Your saved drives stay, '
          'and you can undo this.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Learn again'),
          ),
        ],
      ),
    );
    if (yes == true) await service.learnAgain(family);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final since = service.relearn[family];
    if (since == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => _ask(context),
          icon: const Icon(Icons.restart_alt_rounded),
          label: const Text('Learn again after a repair'),
        ),
      );
    }
    return Panel(
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Learning again since '
              '${localDateTime(since, since.toLocal().timeZoneOffset.inMinutes)}',
              style: text.bodyMedium!.copyWith(color: AppColors.text),
            ),
          ),
          TextButton(
            onPressed: () => service.undoLearnAgain(family),
            child: const Text('Undo'),
          ),
        ],
      ),
    );
  }
}
