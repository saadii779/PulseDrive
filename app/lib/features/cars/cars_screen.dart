import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/empty_state.dart';
import '../../models/vehicle.dart';
import '../../services/session/drive_session.dart';
import '../../services/storage/vehicle_repository.dart';
import 'car_form_screen.dart';

/// My cars: add, edit, delete.
class CarsScreen extends StatelessWidget {
  const CarsScreen({super.key});

  Future<void> _delete(BuildContext context, Vehicle car) async {
    final session = context.read<DriveSession>();
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${car.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await session.deleteVehicle(car.id);
    } on VehicleInUseException catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Delete its ${plural(e.tripCount, 'trip')} first'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<DriveSession>();
    return Scaffold(
      appBar: AppBar(title: const Text('My cars')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const CarFormScreen())),
        icon: const Icon(Icons.add),
        label: const Text('Add car'),
      ),
      body: session.vehicles.isEmpty
          ? const EmptyState(
              icon: Icons.directions_car,
              title: 'No cars yet',
              message: 'Add the car you will record in.',
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final car in session.vehicles)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        car.id == session.selected?.id
                            ? Icons.check_circle
                            : Icons.directions_car,
                        color: AppColors.teal,
                      ),
                      title: Text(car.name),
                      subtitle: Text(
                        '${car.make} ${car.model} ${car.year} · '
                        '${car.transmission == Transmission.automatic ? 'Automatic' : 'Manual'}'
                        '${car.vin == null ? '' : '\nVIN ${car.vin}'}',
                      ),
                      isThreeLine: car.vin != null,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CarFormScreen(vehicle: car),
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Delete car',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _delete(context, car),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
