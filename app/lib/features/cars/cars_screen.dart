import 'package:flutter/material.dart';

import '../../core/app_services.dart';
import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../models/vehicle.dart';
import '../../services/health/demo_car.dart';
import 'car_form.dart';

class CarsScreen extends StatefulWidget {
  const CarsScreen({super.key});

  @override
  State<CarsScreen> createState() => _CarsScreenState();
}

class _CarsScreenState extends State<CarsScreen> {
  bool _adding = false;

  Future<void> _edit(BuildContext context, [Vehicle? car]) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(title: Text(car == null ? 'Add a car' : 'Change car')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [CarForm(car: car, onSaved: () => Navigator.pop(context))],
        ),
      ),
    ),
  );

  Future<void> _select(BuildContext context, Vehicle car) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ServicesScope.read(context).session.selectVehicle(car.id);
    } on StateError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _addDemo() async {
    setState(() => _adding = true);
    final AppServices(:session, :trips, :learning) = ServicesScope.read(
      context,
    );
    final messenger = ScaffoldMessenger.of(context);
    try {
      final car = await session.addVehicle(demoCarDraft);
      await addDemoDrives(trips, car.id, count: 3);
      if (session.recorder.current == null) await session.selectVehicle(car.id);
      await learning.refresh();
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not add the demo car. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _removeDemo(Vehicle car) async {
    final session = ServicesScope.read(context).session;
    final messenger = ScaffoldMessenger.of(context);
    if (session.recorder.current != null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Stop the recording first.')),
      );
      return;
    }
    await session.deleteVehicle(car.id);
    final rest = session.vehicles;
    if (session.selected == null && rest.isNotEmpty) {
      await session.selectVehicle(rest.first.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final session = ServicesScope.of(context).session;
    return Scaffold(
      appBar: AppBar(title: const Text('My cars')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          for (final car in session.vehicles) ...[
            Panel(
              onTap: () => _select(context, car),
              outline: car.id == session.selected?.id
                  ? AppColors.primary
                  : AppColors.border,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(car.name, style: text.titleMedium),
                        Text(
                          car.demo
                              ? 'Pretend drives, to show how learning works'
                                    '${car.id == session.selected?.id ? ', in use' : ''}'
                              : [
                                  car.transmission == Transmission.manual
                                      ? 'Manual'
                                      : 'Automatic',
                                  if (car.engineCc != null)
                                    '${car.engineCc} cc',
                                  if (car.id == session.selected?.id) 'in use',
                                ].join(', '),
                          style: text.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                  if (car.demo)
                    IconButton(
                      tooltip: 'Remove the demo car',
                      onPressed: () => _removeDemo(car),
                      icon: const Icon(Icons.delete_outline_rounded),
                    )
                  else
                    IconButton(
                      tooltip: 'Change ${car.name}',
                      onPressed: () => _edit(context, car),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          FilledButton(
            onPressed: () => _edit(context),
            child: const Text('Add a car'),
          ),
          if (!session.vehicles.any((c) => c.demo))
            TextButton(
              onPressed: _adding ? null : _addDemo,
              child: Text(_adding ? 'Adding the demo car' : 'Try a demo car'),
            ),
        ],
      ),
    );
  }
}
