import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../services/session/drive_session.dart';
import 'car_form_screen.dart';

/// Choose which car the next trips belong to.
Future<void> showCarPicker(BuildContext context) {
  final session = context.read<DriveSession>();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) =>
        ChangeNotifierProvider.value(value: session, child: const _CarPicker()),
  );
}

class _CarPicker extends StatelessWidget {
  const _CarPicker();

  @override
  Widget build(BuildContext context) {
    final session = context.watch<DriveSession>();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Which car are you in?',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            for (final car in session.vehicles)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  car.id == session.selected?.id
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  color: AppColors.teal,
                ),
                title: Text(car.name),
                subtitle: Text('${car.make} ${car.model} ${car.year}'),
                onTap: () async {
                  final navigator = Navigator.of(context);
                  final messenger = ScaffoldMessenger.of(context);
                  try {
                    await session.selectVehicle(car.id);
                    navigator.pop();
                  } on StateError catch (e) {
                    messenger.showSnackBar(SnackBar(content: Text(e.message)));
                  }
                },
              ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context)
                  ..pop()
                  ..push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CarFormScreen(),
                    ),
                  );
              },
              icon: const Icon(Icons.add),
              label: const Text('Add car'),
            ),
          ],
        ),
      ),
    );
  }
}
