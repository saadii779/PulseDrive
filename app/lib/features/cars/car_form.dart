import 'package:flutter/material.dart';

import '../../core/services_scope.dart';
import '../../models/vehicle.dart';

/// Adds a car, or changes [car].
class CarForm extends StatefulWidget {
  const CarForm({super.key, this.car, required this.onSaved});
  final Vehicle? car;
  final VoidCallback onSaved;

  @override
  State<CarForm> createState() => _CarFormState();
}

class _CarFormState extends State<CarForm> {
  final _form = GlobalKey<FormState>();
  late final _make = TextEditingController(text: widget.car?.make ?? 'Honda');
  late final _model = TextEditingController(text: widget.car?.model ?? 'Civic');
  late final _year = TextEditingController(
    text: widget.car?.year.toString() ?? '',
  );
  late final _cc = TextEditingController(
    text: widget.car?.engineCc?.toString() ?? '',
  );
  late Transmission? _transmission = widget.car?.transmission;
  bool _askGearbox = false;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_make, _model, _year, _cc]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final valid = _form.currentState!.validate();
    setState(() => _askGearbox = _transmission == null);
    if (!valid || _transmission == null || _saving) return;
    setState(() => _saving = true);
    final session = ServicesScope.read(context).session;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final make = _make.text.trim();
    final model = _model.text.trim();
    final year = int.parse(_year.text);
    final cc = int.tryParse(_cc.text);
    final car = widget.car;
    try {
      if (car == null) {
        final added = await session.addVehicle(
          VehicleDraft(
            name: '$make $model $year',
            make: make,
            model: model,
            year: year,
            transmission: _transmission!,
            engineCc: cc,
          ),
        );
        if (session.recorder.current == null) {
          await session.selectVehicle(added.id);
        }
      } else {
        await session.updateVehicle(
          car.copyWith(
            name: '$make $model $year',
            make: make,
            model: model,
            year: year,
            transmission: _transmission,
            engineCc: () => cc,
          ),
        );
      }
      if (mounted) widget.onSaved();
    } catch (_) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Could not save the car. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String? _needed(String? v) =>
      (v ?? '').trim().isEmpty ? 'Fill this in' : null;

  static String? _yearError(String? v) {
    final year = int.tryParse(v ?? '');
    return year == null || year < 1996 || year > DateTime.now().year + 1
        ? 'Enter the model year, 1996 or later'
        : null;
  }

  static String? _ccError(String? v) {
    if ((v ?? '').isEmpty) return null;
    final cc = int.tryParse(v!);
    return cc == null || cc < 500 || cc > 8000 ? 'Between 500 and 8000' : null;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget field(
      TextEditingController controller,
      String label,
      String? Function(String?) check, {
      bool number = false,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        validator: check,
        keyboardType: number ? TextInputType.number : null,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: label,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          field(_make, 'Make', _needed),
          field(_model, 'Model', _needed),
          field(_year, 'Model year', _yearError, number: true),
          field(_cc, 'Engine cc (optional)', _ccError, number: true),
          SegmentedButton<Transmission>(
            showSelectedIcon: false,
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: Transmission.manual, label: Text('Manual')),
              ButtonSegment(
                value: Transmission.automatic,
                label: Text('Automatic'),
              ),
            ],
            selected: {?_transmission},
            onSelectionChanged: (s) =>
                setState(() => _transmission = s.firstOrNull),
          ),
          if (_askGearbox && _transmission == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Choose manual or automatic',
                style: text.bodySmall!.copyWith(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(widget.car == null ? 'Add car' : 'Save car'),
          ),
        ],
      ),
    );
  }
}
