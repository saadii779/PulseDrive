import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/gauge.dart';
import '../../core/widgets/panel.dart';
import '../../models/obd.dart';
import '../../models/trip.dart';
import '../../services/quality/reading_rules.dart';
import '../home/connect_sheet.dart';

/// Older than this is not live any more (USER_STORIES E1-US3).
const staleAfter = Duration(seconds: 5);

/// What may be shown for one signal right now.
class LiveReading {
  /// Null when there is nothing honest to show; [note] says why.
  final double? value;
  final String? note;

  /// The value is the last one, not the current one.
  final bool stale;
  const LiveReading(this.value, {this.note, this.stale = false});

  factory LiveReading.of(
    ObdParameter parameter, {
    required bool connected,
    required Set<ObdParameter> supported,
    required ObdSample? sample,
    required DateTime now,
  }) {
    if (!connected) return const LiveReading(null, note: 'Not connected');
    if (!parameter.isAdapterCommand &&
        supported.isNotEmpty &&
        !supported.contains(parameter)) {
      return const LiveReading(null, note: 'Not given by this car');
    }
    if (sample == null) return const LiveReading(null, note: 'Waiting');
    final value = sample.value;
    if (sample.status != ObdSampleStatus.valid || value == null) {
      return const LiveReading(null, note: 'No reading');
    }
    if (readingRules[parameter]?.rejects(value) ?? false) {
      return const LiveReading(null, note: 'Sensor error');
    }
    final age = now.difference(sample.receivedAt);
    return age > staleAfter
        ? LiveReading(value, note: '${age.inSeconds} s old', stale: true)
        : LiveReading(value);
  }
}

/// Readings from the connected car.
class RealLive extends StatefulWidget {
  const RealLive({super.key});

  @override
  State<RealLive> createState() => _RealLiveState();
}

class _RealLiveState extends State<RealLive> {
  /// Without new readings nothing would repaint, and an old value would look live.
  late final Timer _age = Timer.periodic(
    const Duration(seconds: 1),
    (_) => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    _age.isActive;
  }

  @override
  void dispose() {
    _age.cancel();
    super.dispose();
  }

  static const _dials = {
    ObdParameter.speed,
    ObdParameter.rpm,
    ObdParameter.coolant,
  };

  @override
  Widget build(BuildContext context) {
    final services = ServicesScope.of(context);
    final text = Theme.of(context).textTheme;
    final obd = services.obd;
    return ListenableBuilder(
      listenable: obd,
      builder: (context, _) {
        final now = DateTime.now();
        final samples = obd.samples;
        LiveReading read(ObdParameter p) => LiveReading.of(
          p,
          connected: obd.isConnected,
          supported: obd.supported,
          sample: samples[p],
          now: now,
        );
        Widget dial(
          ObdParameter p,
          String label,
          double maximum, {
          int divisions = 6,
          double tickDivisor = 1,
        }) {
          final r = read(p);
          return Column(
            children: [
              // A dial has no room to explain an old value, so it goes blank.
              Gauge(
                label: label,
                unit: p.unit,
                value: r.stale ? null : r.value,
                maximum: maximum,
                divisions: divisions,
                tickDivisor: tickDivisor,
              ),
              if (r.note != null && obd.isConnected)
                Text(
                  r.stale
                      ? 'Last ${r.value!.toStringAsFixed(p.decimals)}, ${r.note}'
                      : r.note!,
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
            ],
          );
        }

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          children: [
            Text('Live', style: text.headlineSmall),
            const SizedBox(height: 14),
            if (!obd.isConnected)
              Panel(
                onTap: () => showConnectSheet(context),
                child: Row(
                  children: [
                    const Icon(
                      Icons.bluetooth_rounded,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Connect the adapter to see readings',
                        style: text.titleMedium,
                      ),
                    ),
                  ],
                ),
              )
            else
              _RealConditions(services, read(ObdParameter.ambient)),
            const SizedBox(height: 14),
            Panel(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 230),
                  child: dial(ObdParameter.speed, 'Speed', 240),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Panel(
                    padding: const EdgeInsets.all(12),
                    child: dial(
                      ObdParameter.rpm,
                      'RPM',
                      8000,
                      divisions: 8,
                      tickDivisor: 1000,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Panel(
                    padding: const EdgeInsets.all(12),
                    child: dial(
                      ObdParameter.coolant,
                      'Coolant',
                      140,
                      divisions: 7,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text('Other readings', style: text.titleLarge),
            const SizedBox(height: 6),
            for (final p in ObdParameter.values)
              if (!_dials.contains(p)) ...[
                _ReadingRow(p, read(p)),
                const Divider(),
              ],
          ],
        );
      },
    );
  }
}

class _ReadingRow extends StatelessWidget {
  const _ReadingRow(this.parameter, this.reading);
  final ObdParameter parameter;
  final LiveReading reading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final value = reading.value;
    final shown = value == null
        ? null
        : parameter == ObdParameter.fuelSystem
        ? fuelSystemLabel(value.round())
        : '${value.toStringAsFixed(parameter.decimals)} ${parameter.unit}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(child: Text(parameter.label, style: text.bodyMedium)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (shown != null)
                  Text(
                    shown,
                    textAlign: TextAlign.end,
                    style: text.titleMedium!.copyWith(
                      color: reading.stale ? AppColors.textFaint : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                if (reading.note != null)
                  Text(
                    reading.note!,
                    textAlign: TextAlign.end,
                    style: text.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RealConditions extends StatelessWidget {
  const _RealConditions(this.services, this.outside);
  final AppServices services;
  final LiveReading outside;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final recorder = services.recorder;
    final recording = recorder.current != null;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            recording ? recorder.drivingState.state.label : 'Not recording yet',
            style: text.titleMedium,
          ),
          Text(
            outside.value == null
                ? 'Outside temperature: ${outside.note!.toLowerCase()}'
                : '${outside.value!.round()} °C outside'
                      '${outside.stale ? ', ${outside.note}' : ''}',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                !recording
                    ? 'AC can be set once recording starts'
                    : recorder.acState == AcState.unknown
                    ? 'Is the AC on?'
                    : 'AC',
                style: text.bodyMedium!.copyWith(color: AppColors.text),
              ),
              if (recording)
                SegmentedButton<AcState>(
                  showSelectedIcon: false,
                  emptySelectionAllowed: true,
                  segments: const [
                    ButtonSegment(value: AcState.off, label: Text('Off')),
                    ButtonSegment(value: AcState.on, label: Text('On')),
                  ],
                  selected: {
                    if (recorder.acState != AcState.unknown) recorder.acState,
                  },
                  onSelectionChanged: (s) {
                    // Tapping the chosen one again changes nothing.
                    final choice = s.firstOrNull;
                    if (choice != null) {
                      unawaited(recorder.setAc(choice == AcState.on));
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}
