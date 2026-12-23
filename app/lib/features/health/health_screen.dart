import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/app_services.dart';
import '../../core/format.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/bi_text.dart';
import '../../core/widgets/motion.dart';
import '../../core/widgets/panel.dart';
import '../../data/sample_data.dart';
import '../../models/health.dart';
import '../../services/health/demo_car.dart';
import '../../services/health/learning_service.dart';
import 'health_detail_screen.dart';
import 'health_state.dart';
import 'learning_view.dart';

/// What PulseDrive has learnt about this car, and what it still needs.
class HealthScreen extends StatefulWidget {
  const HealthScreen({super.key});

  @override
  State<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends State<HealthScreen> {
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Drives that had no internet for the weather get another try here.
    final learning = ServicesScope.read(context).learning;
    if (learning.weatherWaiting > 0 && (learning.weatherAllowed ?? false)) {
      unawaited(learning.refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = ServicesScope.of(context);
    final sample = showsSample(context);
    return ListenableBuilder(
      listenable: services.learning,
      builder: (context, _) {
        final text = Theme.of(context).textTheme;
        final learning = services.learning;
        final car = services.session.selected;
        final all = [
          for (final f in FaultFamily.values)
            sample ? SampleData.of(f) : familyView(learning.learning, f),
        ];
        final shared = sharedProgress(all);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Text('Health', style: text.headlineSmall),
            const SizedBox(height: 4),
            Text(
              'PulseDrive learns how this car normally behaves in different '
              'heat, AC use and traffic. It does not look for faults yet.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (!sample) ...[
              if (learning.failed) ...[
                Text(
                  'Could not work out what is normal. Your drives are saved. '
                  'Free some storage and open this screen again.',
                  style: text.bodyMedium!.copyWith(
                    color: AppColors.warningText,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (car?.demo ?? false) ...[
                DemoDrives(services),
                const SizedBox(height: 12),
              ],
              WeatherPanel(learning),
            ],
            if (shared != null) ...[
              Panel(child: LearningPanel(shared)),
              const SizedBox(height: 12),
            ],
            for (final health in all) ...[
              _FamilyPanel(
                health,
                sample: sample,
                showProgress: health.learning?.next.en != shared?.next.en,
              ),
              const SizedBox(height: 12),
            ],
            if (!sample) _LeftOut(learning),
          ],
        );
      },
    );
  }
}

class _FamilyPanel extends StatelessWidget {
  const _FamilyPanel(
    this.health, {
    required this.sample,
    required this.showProgress,
  });
  final FamilyHealth health;
  final bool sample;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = stateColor(health.state);
    final learning = health.learning;
    return Panel(
      onTap: () => openHealthDetail(context, health.family, sample: sample),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(health.family.icon, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BiText(health.family.label, style: text.titleMedium),
                    BiText(
                      health.summary,
                      style: text.bodySmall!.copyWith(color: color),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textSoft,
              ),
            ],
          ),
          if (learning != null && showProgress) ...[
            const SizedBox(height: 14),
            LearningPanel(learning),
          ],
        ],
      ),
    );
  }
}

/// Learning is shown by coverage, so the owner knows what to drive next.
class LearningPanel extends StatelessWidget {
  const LearningPanel(this.learning, {super.key});
  final LearningProgress learning;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final urdu = AppScope.of(context).language == AppLanguage.urdu;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: learning.fraction,
            minHeight: 6,
            color: AppColors.primary,
            backgroundColor: AppColors.track,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '${math.min(learning.days, LearningProgress.daysNeeded)} of '
          '${LearningProgress.daysNeeded} days, '
          '${math.min(learning.minutes, LearningProgress.minutesNeeded)} of '
          '${LearningProgress.minutesNeeded} minutes',
          style: text.bodySmall,
        ),
        BiText(
          learning.next,
          style: text.bodySmall!.copyWith(
            color: AppColors.text,
            height: urdu ? 1.75 : null,
          ),
        ),
      ],
    );
  }
}

/// Asks once before anything is looked up online.
class WeatherPanel extends StatelessWidget {
  const WeatherPanel(this.learning, {super.key});
  final LearningService learning;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final waiting = learning.weatherWaiting, lost = learning.weatherLost;
    if (waiting > 0 && learning.weatherAllowed == null) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Look up the outside temperature?', style: text.titleMedium),
              const SizedBox(height: 4),
              Text(
                'This car does not report it, and what is normal depends on it. '
                'PulseDrive would send the date and the rough area of each '
                'drive (about 11 km) to open-meteo.com. Nothing about you or '
                'your car is sent.',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => learning.allowWeather(true),
                    child: const Text('Look it up'),
                  ),
                  TextButton(
                    onPressed: () => learning.allowWeather(false),
                    child: const Text('No thanks'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    final line = waiting > 0
        ? learning.weatherAllowed!
              ? '${plural(waiting, 'drive')} without an outside temperature. '
                    'PulseDrive tries again when you open this screen with '
                    'internet.'
              : '${plural(waiting, 'drive')} without an outside temperature. '
                    'You can allow the lookup in Profile.'
        : lost > 0
        ? '${plural(lost, 'drive')} without an outside temperature, because no '
              'location was saved. Allow location before the next drive.'
        : null;
    if (line == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(line, style: text.bodyMedium),
    );
  }
}

/// Lets the demo car drive on, to watch learning go from nothing to done.
class DemoDrives extends StatefulWidget {
  const DemoDrives(this.services, {super.key});
  final AppServices services;

  @override
  State<DemoDrives> createState() => _DemoDrivesState();
}

class _DemoDrivesState extends State<DemoDrives> {
  bool _busy = false;

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _busy = true);
    final services = widget.services;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await addDemoDrives(
        services.trips,
        services.session.selected!.id,
        count: 2,
      );
      await services.learning.refresh();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not add the drives. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final drives = widget.services.learning.drives.length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Demo car: pretend drives', style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            '${plural(drives, 'drive')} so far, two a day. They are made up by '
            'the app and say nothing about a real car.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 10),
          PressScale(
            child: FilledButton.icon(
              onPressed: _busy || drives >= demoDriveLimit ? null : _add,
              icon: const Icon(Icons.add_road_rounded, size: 19),
              label: Text(_busy ? 'Driving' : 'Drive one more day'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Drives that were not allowed to teach, and why (E4-US4).
class _LeftOut extends StatelessWidget {
  const _LeftOut(this.learning);
  final LearningService learning;
  static const _shown = 5;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final blocked = learning.learning?.blocked ?? const {};
    if (blocked.isEmpty) return const SizedBox.shrink();
    // Newest first, as in Trips.
    final rows = [
      for (final trip in learning.drives.values)
        if (blocked[trip.id] != null) (trip, blocked[trip.id]!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          '${plural(rows.length, 'drive')} left out',
          style: text.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'A drive that may show a fault must not teach what is normal.',
          style: text.bodyMedium,
        ),
        const SizedBox(height: 8),
        for (final (trip, block) in rows.take(_shown))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tripDate(trip), style: text.titleSmall),
                BiText(block.reason, style: text.bodyMedium),
              ],
            ),
          ),
        if (rows.length > _shown)
          Text('and ${rows.length - _shown} more', style: text.bodyMedium),
      ],
    );
  }
}
