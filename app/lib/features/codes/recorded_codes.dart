import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/format.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../models/trip.dart';
import '../trips/recorded_trip_screen.dart';

/// The codes this car last gave, and when. Empty is not the same as not read.
class RecordedCodes extends StatefulWidget {
  const RecordedCodes({super.key});

  @override
  State<RecordedCodes> createState() => _RecordedCodesState();
}

class _RecordedCodesState extends State<RecordedCodes> {
  AppServices? _services;
  Trip? _lastScanned;
  bool _loading = true;
  bool _checking = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_services != null) return;
    _services = ServicesScope.of(context);
    unawaited(_load());
  }

  Future<void> _load() async {
    final trips = await _services!.trips.list(
      vehicleId: _services!.session.selected?.id,
    );
    if (!mounted) return;
    setState(() {
      _lastScanned = trips.where((t) => t.scanned).firstOrNull;
      _loading = false;
    });
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    await _services!.obd.scanDtc();
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final services = ServicesScope.of(context);
    return ListenableBuilder(
      listenable: services.obd,
      builder: (context, _) => _body(context, services),
    );
  }

  Widget _body(BuildContext context, AppServices services) {
    final text = Theme.of(context).textTheme;
    final obd = services.obd;
    // The adapter's own last check counts only while it is on this car.
    final now = obd.isConnected ? obd.lastScan : null;
    final trip = _lastScanned;
    final stored = now != null ? now.stored : trip?.storedCodes;
    final pending = now != null ? now.pending : trip?.pendingCodes;
    final milOn = now != null ? now.milOn : trip?.milOn;
    final at = now?.at ?? trip?.scanAt;
    final simulated = now != null
        ? obd.device?.isSimulated ?? false
        : trip != null && isSimulated(trip);
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loading && now == null)
          const LinearProgressIndicator()
        else if (at == null)
          Text(
            'This car has not been checked yet. Codes are read at the start of '
            'every drive.',
            style: text.bodyMedium,
          )
        else ...[
          if (simulated) ...[
            Text('Simulated car, not a real one', style: text.bodySmall),
            const SizedBox(height: 6),
          ],
          Text('Read ${localDateTime(at, offset)}', style: text.bodyMedium),
          Text(
            'Engine light: ${switch (milOn) {
              null => 'could not be read',
              true => 'on',
              false => 'off',
            }}',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 14),
          _group(text, 'Stored by the car', stored),
          const SizedBox(height: 12),
          _group(text, 'Pending, not confirmed yet', pending),
          if ((stored?.isNotEmpty ?? false) || (pending?.isNotEmpty ?? false))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                'What each code means is not in the app yet. Show the code to '
                'your mechanic.',
                style: text.bodyMedium,
              ),
            ),
        ],
        const SizedBox(height: 16),
        if (obd.isReady)
          FilledButton(
            onPressed: _checking ? null : _check,
            child: Text(_checking ? 'Reading codes' : 'Check now'),
          )
        else
          Text(
            'Connect the adapter with the ignition on to check now.',
            style: text.bodySmall,
          ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _group(TextTheme text, String title, List<String>? codes) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: text.bodyMedium),
        const SizedBox(height: 4),
        if (codes == null)
          Text('Could not be read', style: text.titleMedium)
        else if (codes.isEmpty)
          Text('None', style: text.titleMedium)
        else
          for (final code in codes)
            Text(
              code,
              style: text.headlineSmall!.copyWith(color: AppColors.warningText),
            ),
      ],
    ),
  );
}
