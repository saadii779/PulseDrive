import 'package:flutter/material.dart';

import '../../core/services_scope.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/panel.dart';
import '../../models/vehicle.dart';
import 'car_form.dart';

class CarsScreen extends StatelessWidget {
  const CarsScreen({super.key});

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
                          [
                            car.transmission == Transmission.manual
                                ? 'Manual'
                                : 'Automatic',
                            if (car.engineCc != null) '${car.engineCc} cc',
                            if (car.id == session.selected?.id) 'in use',
                          ].join(', '),
                          style: text.bodyMedium,
                        ),
                      ],
                    ),
                  ),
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
        ],
      ),
    );
  }
}
