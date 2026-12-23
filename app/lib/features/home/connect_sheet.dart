import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/app_services.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../models/obd.dart';
import '../../services/obd/simulated_car.dart';
import '../cars/car_form.dart';

Future<void> showConnectSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const _ConnectSheet(),
    );

class _ConnectSheet extends StatefulWidget {
  const _ConnectSheet();

  @override
  State<_ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<_ConnectSheet> {
  AppServices? _services;
  bool _starting = false;
  bool _batteryLimited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_services != null) return;
    final services = _services = ServicesScope.read(context);
    scheduleMicrotask(services.obd.loadDevices);
    unawaited(_checkBattery());
  }

  Future<void> _checkBattery() async {
    final free = await _services!.background.batteryUnrestricted();
    if (mounted) setState(() => _batteryLimited = !free);
  }

  Future<void> _connect(ObdDevice device) async {
    if (_starting) return;
    setState(() => _starting = true);
    AppScope.of(context).sample = null;
    final services = _services!;
    try {
      // Both are optional: without them the trip is still recorded.
      await services.background.requestNotifications();
      await services.location.requestPermission();
    } catch (_) {}
    if (mounted) setState(() => _starting = false);
    await services.session.connect(device);
  }

  @override
  Widget build(BuildContext context) {
    final services = ServicesScope.of(context);
    final hasCar = services.session.selected != null;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: hasCar
          ? ListenableBuilder(
              listenable: services.obd,
              builder: (context, _) => _adapter(context, services),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Which car is this?',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  'PulseDrive learns each car separately. Petrol cars only.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 16),
                CarForm(onSaved: () {}),
              ],
            ),
    );
  }

  Widget _adapter(BuildContext context, AppServices services) {
    final text = Theme.of(context).textTheme;
    final obd = services.obd;
    final demo = services.session.selected!.demo;
    final busy =
        _starting ||
        obd.isBusy ||
        obd.status == ObdConnectionStatus.reconnecting;
    if (obd.isConnected || busy) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            obd.isConnected
                ? 'Connected'
                : obd.status == ObdConnectionStatus.reconnecting
                ? 'Adapter lost, trying again'
                : 'Connecting',
            style: text.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(obd.device?.name ?? 'Adapter', style: text.bodyMedium),
          const SizedBox(height: 14),
          if (busy) const LinearProgressIndicator(),
          if (obd.isConnected) ...[
            _fact(text, 'Car', services.session.selected!.name),
            _fact(
              text,
              'Engine computer',
              obd.isReady ? 'Answering' : 'Silent, ignition off?',
            ),
            _fact(text, 'Adapter reply time', _replyTime(obd.samples)),
            if (obd.protocol != null) _fact(text, 'Protocol', obd.protocol!),
            const SizedBox(height: 8),
            Text(
              'Recording starts by itself when the engine runs, and stops when '
              'it stops.',
              style: text.bodyMedium,
            ),
            if (services.session.backgroundUnavailable) ...[
              const SizedBox(height: 8),
              Text(
                'Android did not allow background recording. Keep the app open '
                'during the drive.',
                style: text.bodyMedium!.copyWith(color: AppColors.warningText),
              ),
            ] else if (_batteryLimited) ...[
              const SizedBox(height: 8),
              Text(
                'Battery saving may stop a recording while the screen is off.',
                style: text.bodyMedium,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () async {
                    await services.background.requestBatteryUnrestricted();
                    await _checkBattery();
                  },
                  child: const Text('Allow recording with the screen off'),
                ),
              ),
            ],
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _starting ? null : services.session.disconnect,
            style: FilledButton.styleFrom(backgroundColor: AppColors.text),
            child: Text(obd.isConnected ? 'Disconnect' : 'Cancel'),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Choose your adapter', style: text.titleLarge),
        const SizedBox(height: 6),
        Text(
          'Plug it into the car, turn the ignition on, and pair it once in '
          'Bluetooth settings. The usual PIN is 1234 or 0000.',
          style: text.bodyMedium,
        ),
        if (obd.error != null) ...[
          const SizedBox(height: 12),
          Text(
            obd.error!,
            style: text.bodyMedium!.copyWith(color: AppColors.danger),
          ),
        ],
        const SizedBox(height: 10),
        if (demo)
          Text(
            'The demo car has no adapter. Choose your own car in Profile, My '
            'cars, to record a real drive.',
            style: text.bodyMedium!.copyWith(color: AppColors.warningText),
          ),
        if (!demo && obd.loadingDevices) const LinearProgressIndicator(),
        if (!demo)
          for (final device in obd.devices)
            _device(device, Icons.bluetooth_rounded, device.address),
        if (!demo &&
            !obd.loadingDevices &&
            obd.devices.isEmpty &&
            obd.error == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('No paired adapters yet.', style: text.titleSmall),
          ),
        const Divider(),
        _device(
          SimulatedCar.device,
          Icons.smart_toy_outlined,
          'No adapter needed. Its trips are marked as tests.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: obd.openSettings,
              child: const Text('Bluetooth settings'),
            ),
            TextButton(
              onPressed: obd.loadDevices,
              child: const Text('Look again'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'PulseDrive only reads from the car. It saves one approximate '
          'location per trip, to look up the outside temperature if you allow '
          'it.',
          style: text.bodySmall,
        ),
      ],
    );
  }

  Widget _device(ObdDevice device, IconData icon, String detail) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: AppColors.primary),
    title: Text(device.name),
    subtitle: Text(detail),
    trailing: const Icon(Icons.chevron_right_rounded),
    onTap: () => _connect(device),
  );

  Widget _fact(TextTheme text, String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(name, style: text.bodyMedium)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(value, textAlign: TextAlign.end, style: text.titleSmall),
        ),
      ],
    ),
  );
}

/// Android gives no signal strength for this kind of link, so the reply time
/// stands in for it.
String _replyTime(Map<ObdParameter, ObdSample> samples) {
  if (samples.isEmpty) return 'Measuring';
  final times = [for (final s in samples.values) s.latencyMs]..sort();
  final ms = times[times.length ~/ 2];
  final word = ms < 150
      ? 'good'
      : ms < 400
      ? 'slow'
      : 'very slow';
  return '$ms ms, $word';
}
