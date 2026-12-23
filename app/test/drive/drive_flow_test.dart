import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/core/widgets/gauge.dart';
import 'package:pulsedrive/main.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/obd/simulated_car.dart';

import '../support/fake_car.dart';
import '../support/fakes.dart';
import '../support/test_services.dart';
import '../support/ui.dart';

Future<void> _tab(WidgetTester tester, String name) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(name)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  // Lists build only what is near the screen.
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(finder);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

double? _gauge(WidgetTester tester, String label) => tester
    .widgetList<Gauge>(find.byType(Gauge))
    .firstWhere((g) => g.label == label)
    .value;

/// A finished trip of the selected car, two minutes long.
Future<Trip> _savedTrip(
  AppServices services, {
  String adapterName = 'OBDII',
}) async {
  final start = DateTime.utc(2026, 12, 10, 8, 30);
  final trip = await services.trips.start(
    TripStart(
      vehicleId: services.session.selected!.id,
      adapterName: adapterName,
      supportedPids: const [0x0C, 0x05],
      startedAt: start,
      tzOffsetMin: 300,
      appVersion: '1.0.0',
    ),
  );
  await services.trips.appendSamples(trip.id, [
    for (var i = 0; i < 60; i++)
      ObdSample(
        parameter: ObdParameter.coolant,
        value: 80 + i / 10,
        status: ObdSampleStatus.valid,
        requestedAt: start.add(Duration(seconds: i * 2)),
        receivedAt: start.add(Duration(seconds: i * 2)),
        latencyMs: 40,
      ),
  ]);
  for (final (second, type, value) in [
    (0, TripEventType.state, 'idling'),
    (60, TripEventType.state, 'cityCruising'),
    (60, TripEventType.ac, 'on'),
  ]) {
    await services.trips.addEvent(
      trip.id,
      TripEvent(
        at: start.add(Duration(seconds: second)),
        type: type,
        value: value,
      ),
    );
  }
  return services.trips.finish(
    trip.id,
    endedAt: start.add(const Duration(seconds: 120)),
    reason: TripEndReason.engineOff,
  );
}

void main() {
  testWidgets('add a car, connect, record, stop, open the trip', (
    tester,
  ) async {
    final car = FakeCar()..storedCodes = ['P0133'];
    final background = FakeBackgroundService();
    final services = await testServices(car: car, background: background);
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.pumpAndSettle();
    expect(find.text('Sample data, not from a car'), findsOneWidget);

    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Add car'));
    expect(find.textContaining('model year'), findsOneWidget);
    expect(find.text('Choose manual or automatic'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Model year'),
      '2021',
    );
    await _tap(tester, find.text('Automatic'));
    await _tap(tester, find.text('Add car'));
    await pumpUntil(tester, () => find.text('OBDII').evaluate().isNotEmpty);
    await _tap(tester, find.text('OBDII'));
    await pumpUntil(tester, () => services.recorder.current != null);
    expect(services.recorder.current, isNotNull);
    await tester.tapAt(const Offset(200, 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // Home shows the real car now, with nothing judged.
    expect(find.text('Sample data, not from a car'), findsNothing);
    expect(find.text('Honda Civic 2021'), findsOneWidget);
    expect(find.text('Not started'), findsNWidgets(4));
    expect(find.text('Recording this drive'), findsOneWidget);

    await _tab(tester, 'Live');
    await tester.pump(const Duration(seconds: 1));
    expect(_gauge(tester, 'Speed'), 50);
    expect(_gauge(tester, 'Coolant'), 83);
    expect(find.text('Is the AC on?'), findsOneWidget);
    await _tap(tester, find.text('On'));
    expect(services.recorder.acState, AcState.on);

    await _tab(tester, 'Home');
    await _tap(tester, find.text('Trouble codes'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('P0133'), findsOneWidget);
    expect(find.text('Sample data, not from a car'), findsNothing);
    await _tap(tester, find.byType(BackButton));

    await _tap(tester, find.text('Stop recording'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Stop'));
    await pumpUntil(tester, () => services.recorder.current == null);
    await _tab(tester, 'Trips');
    await pumpUntil(
      tester,
      () => find.textContaining('Codes: P0133').evaluate().isNotEmpty,
    );
    await _tap(tester, find.textContaining('Codes: P0133'));
    await pumpUntil(tester, () => find.text('Graphs').evaluate().isNotEmpty);
    expect(find.text('Stopped by you'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester, services);
  });

  testWidgets('a trip shows its states, AC time and graphs', (tester) async {
    final shared = <List<String>>[];
    final services = await testServices(shared: shared);
    await services.session.addVehicle(civicDraft);
    await _savedTrip(services);
    await tester.pumpWidget(PulseDriveApp(services: services));
    await _tab(tester, 'Trips');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    expect(find.text('On for 1:00 min'), findsOneWidget);
    expect(find.text('Not read'), findsOneWidget);
    expect(find.textContaining('Idling 1:00 min'), findsOneWidget);
    expect(find.textContaining('City 1:00 min'), findsOneWidget);
    expect(find.text('Coolant temperature (°C)'), findsOneWidget);

    await _tap(tester, find.byTooltip('Export as CSV'));
    await pumpUntil(tester, () => shared.isNotEmpty);
    expect(shared.single, hasLength(2));

    await _tap(tester, find.text('Known fault'));
    await tester.pumpAndSettle();
    expect((await services.trips.list()).single.tag, TripTag.knownFault);

    await _tap(tester, find.text('Delete trip'));
    await tester.tap(find.text('Keep trip'));
    await tester.pumpAndSettle();
    expect(await services.trips.list(), hasLength(1));
    await _tap(tester, find.text('Delete trip'));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete trip'));
    await tester.pumpAndSettle();
    expect(await services.trips.list(), isEmpty);
    expect(find.textContaining('No trips for'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('a simulated trip cannot be turned into a normal one', (
    tester,
  ) async {
    final services = await testServices();
    await services.session.addVehicle(civicDraft);
    await _savedTrip(services, adapterName: SimulatedCar.device.name);
    await tester.pumpWidget(PulseDriveApp(services: services));
    await _tab(tester, 'Trips');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    expect(find.text('Simulated car, not a real one'), findsOneWidget);
    final chips = tester.widgetList<ChoiceChip>(find.byType(ChoiceChip));
    expect(chips.every((c) => c.onSelected == null), isTrue);
    await finish(tester, services);
  });

  testWidgets('sample data can be shown again for a demo', (tester) async {
    final services = await testServices();
    await services.session.addVehicle(civicDraft);
    await tester.pumpWidget(PulseDriveApp(services: services));
    await _tab(tester, 'Profile');
    expect(find.text('Sample data, not from a car'), findsNothing);
    await _tap(tester, find.widgetWithText(SwitchListTile, 'Show sample data'));
    expect(find.text('Sample data, not from a car'), findsOneWidget);
    await _tap(tester, find.widgetWithText(SwitchListTile, 'Show sample data'));
    expect(find.text('Sample data, not from a car'), findsNothing);
    await finish(tester, services);
  });

  testWidgets('real screens fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final services = await testServices();
    await services.session.addVehicle(civicDraft);
    await _savedTrip(services);
    await tester.pumpWidget(PulseDriveApp(services: services));
    for (final tab in ['Home', 'Live', 'Health', 'Trips', 'Profile']) {
      await _tab(tester, tab);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
    await _tab(tester, 'Trips');
    await _tap(tester, find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await finish(tester, services);
  });
}
