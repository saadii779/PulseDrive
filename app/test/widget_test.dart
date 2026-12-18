import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/app.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';

import 'support/fake_car.dart';
import 'support/test_services.dart';
import 'support/ui.dart';

/// Opens the app with one car already added, then connects through the picker.
Future<AppServices> connected(WidgetTester tester, FakeCar car) async {
  final services = await testServices(car: car);
  await services.session.addVehicle(civicDraft);
  await tester.pumpWidget(PulseDriveApp(services: services));
  await tester.tap(find.text('Connect adapter'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OBDII'));
  await pumpUntil(tester, () => services.obd.isConnected);
  return services;
}

void main() {
  testWidgets('app opens on the dashboard and every tab can be reached', (
    tester,
  ) async {
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));

    expect(find.text('PulseDrive'), findsWidgets);
    expect(find.text('Fault families'), findsOneWidget);
    expect(find.text('Add car'), findsOneWidget);

    for (final tab in ['Live', 'Trips', 'Alerts', 'More', 'Home']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }
    expect(find.text('Fault families'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('about screen credits AutoPulseAI', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('About PulseDrive'));
    await tester.pumpAndSettle();
    expect(find.textContaining('AutoPulseAI'), findsOneWidget);
    expect(find.text('Version 0.6.0'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('no car: connect asks to add a car first', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('Live').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose adapter'));
    await tester.pumpAndSettle();
    expect(find.text('Add a car'), findsOneWidget);
    expect(find.text('Choose your OBD-II adapter'), findsNothing);
    await finish(tester, services);
  });

  testWidgets('adding a car selects it and shows setup', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('Add car'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Civic');
    await tester.enterText(find.widgetWithText(TextFormField, 'Make'), 'Honda');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Model'),
      'Civic Oriel',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Year'), '2021');
    await tester.tap(find.text('Automatic'));
    await tester.tap(find.text('Save car'));
    await pumpUntil(tester, () => services.session.selected != null);
    await tester.pumpAndSettle();
    expect(services.session.selected?.name, 'Civic');
    expect(services.session.selected?.transmission, Transmission.automatic);
    expect(find.text('Background recording'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('car form rejects a bad year', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('Add car'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Old');
    await tester.enterText(find.widgetWithText(TextFormField, 'Make'), 'X');
    await tester.enterText(find.widgetWithText(TextFormField, 'Model'), 'Y');
    await tester.enterText(find.widgetWithText(TextFormField, 'Year'), '1950');
    await tester.tap(find.text('Save car'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a year between 1990'), findsOneWidget);
    expect(services.session.vehicles, isEmpty);
    await finish(tester, services);
  });

  testWidgets('choosing the paired adapter connects and shows live data', (
    tester,
  ) async {
    final services = await connected(tester, FakeCar());
    await tester.pump(const Duration(seconds: 2)); // a few polling rounds
    expect(services.obd.isReady, isTrue, reason: services.obd.error);
    expect(find.text('Live data'), findsOneWidget);
    expect(find.byKey(const Key('driving-state-card')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Copy car report'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Copy car report'), findsOneWidget);
    // The reading tiles sit below the driving-state card and adapter details.
    await tester.scrollUntilVisible(
      find.text('Battery voltage'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Engine RPM'), findsOneWidget);
    expect(find.text('Battery voltage'), findsOneWidget);
    expect(find.text('1726 rpm'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('engine running shows recording banner and AC buttons', (
    tester,
  ) async {
    final services = await connected(tester, FakeCar());
    await pumpUntil(tester, () => services.recorder.current != null);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('Recording · 00:0'), findsOneWidget);
    expect(find.text('AC: not set'), findsOneWidget);
    expect(find.text('AC ON'), findsOneWidget);
    expect(find.text('AC OFF'), findsOneWidget);
    expect(find.text('Stop trip'), findsOneWidget);
    await tester.tap(find.text('Home').last);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Recording · 00:0'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('tapping AC ON records an event and fills the button', (
    tester,
  ) async {
    final services = await connected(tester, FakeCar());
    await pumpUntil(tester, () => services.recorder.current != null);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('AC ON'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(services.recorder.acState, AcState.on);
    expect(find.text('AC: on'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('AC ON'),
        matching: find.byType(FilledButton),
      ),
      findsOneWidget,
    );
    final events = await services.trips.events(services.recorder.current!.id);
    expect(events.single.value, 'on');
    await finish(tester, services);
  });

  testWidgets('ignition off shows the ignition-off card', (tester) async {
    final car = FakeCar()..ignitionOn = false;
    final services = await connected(tester, car);
    await tester.pump(const Duration(milliseconds: 300));
    expect(services.obd.status, ObdConnectionStatus.ecuAsleep);
    expect(find.text('Adapter connected · ignition off'), findsWidgets);
    await finish(tester, services);
  });

  testWidgets('vin conflict card offers switch', (tester) async {
    final car = FakeCar()..vin = 'JHMGE8H59DC012345';
    final services = await testServices(car: car);
    await services.session.addVehicle(civicDraft);
    final alto = await services.session.addVehicle(
      const VehicleDraft(
        name: 'Alto',
        make: 'Suzuki',
        model: 'Alto VXR',
        year: 2021,
        transmission: Transmission.manual,
      ),
    );
    await services.vehicles.setVin(alto.id, 'JHMGE8H59DC012345');
    await services.session.load();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('Connect adapter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OBDII'));
    await pumpUntil(tester, () => services.session.vinConflict != null);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('This looks like Alto. Switch?'), findsOneWidget);
    await tester.tap(find.text('Switch'));
    await pumpUntil(tester, () => services.session.selected?.id == alto.id);
    expect(services.session.vinConflict, isNull);
    await finish(tester, services);
  });
}
