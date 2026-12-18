import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../models/vehicle.dart';
import '../../services/session/drive_session.dart';
import '../setup/background_setup_screen.dart';

/// Add or edit a car. Transmission matters for the idle module (E15).
class CarFormScreen extends StatefulWidget {
  const CarFormScreen({super.key, this.vehicle});

  /// Null to add a new car.
  final Vehicle? vehicle;

  @override
  State<CarFormScreen> createState() => _CarFormScreenState();
}

class _CarFormScreenState extends State<CarFormScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.vehicle?.name);
  late final _make = TextEditingController(text: widget.vehicle?.make);
  late final _model = TextEditingController(text: widget.vehicle?.model);
  late final _year = TextEditingController(
    text: widget.vehicle?.year.toString(),
  );
  late final _engine = TextEditingController(
    text: widget.vehicle?.engineCc?.toString(),
  );
  late Transmission _transmission =
      widget.vehicle?.transmission ?? Transmission.manual;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _make, _model, _year, _engine]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _required(String? value) =>
      (value == null || value.trim().isEmpty) ? 'Required' : null;

  String? _yearCheck(String? value) {
    final max = DateTime.now().year + 1;
    final year = int.tryParse(value?.trim() ?? '');
    if (year == null || year < 1990 || year > max) {
      return 'Enter a year between 1990 and $max';
    }
    return null;
  }

  String? _engineCheck(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final cc = int.tryParse(text);
    if (cc == null || cc < 600 || cc > 5000) {
      return 'Engine size is between 600 and 5000 cc';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final session = context.read<DriveSession>();
    final navigator = Navigator.of(context);
    final engine = int.tryParse(_engine.text.trim());
    final existing = widget.vehicle;
    final wasFirst = session.vehicles.isEmpty;
    if (existing == null) {
      await session.addVehicle(
        VehicleDraft(
          name: _name.text,
          make: _make.text,
          model: _model.text,
          year: int.parse(_year.text.trim()),
          transmission: _transmission,
          engineCc: engine,
        ),
      );
    } else {
      await session.updateVehicle(
        existing.copyWith(
          name: _name.text.trim(),
          make: _make.text.trim(),
          model: _model.text.trim(),
          year: int.parse(_year.text.trim()),
          transmission: _transmission,
          engineCc: () => engine,
        ),
      );
    }
    if (!mounted) return;
    if (wasFirst) {
      await navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const BackgroundSetupScreen()),
      );
    } else {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.vehicle != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit car' : 'Add a car')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'PulseDrive learns each car separately, so every trip is saved '
              'under the car it was recorded in.',
              style: TextStyle(color: AppColors.slate),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'e.g. Saad\'s Civic',
              ),
              textCapitalization: TextCapitalization.words,
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _make,
              decoration: const InputDecoration(labelText: 'Make'),
              textCapitalization: TextCapitalization.words,
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _model,
              decoration: const InputDecoration(labelText: 'Model'),
              textCapitalization: TextCapitalization.words,
              validator: _required,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _year,
              decoration: const InputDecoration(labelText: 'Year'),
              keyboardType: TextInputType.number,
              validator: _yearCheck,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _engine,
              decoration: const InputDecoration(
                labelText: 'Engine size (cc, optional)',
              ),
              keyboardType: TextInputType.number,
              validator: _engineCheck,
            ),
            const SizedBox(height: 16),
            const Text(
              'Transmission',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SegmentedButton<Transmission>(
              segments: const [
                ButtonSegment(
                  value: Transmission.manual,
                  label: Text('Manual'),
                ),
                ButtonSegment(
                  value: Transmission.automatic,
                  label: Text('Automatic'),
                ),
              ],
              selected: {_transmission},
              onSelectionChanged: (s) =>
                  setState(() => _transmission = s.first),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(editing ? 'Save changes' : 'Save car'),
            ),
          ],
        ),
      ),
    );
  }
}
