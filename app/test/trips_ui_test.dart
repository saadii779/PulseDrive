import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/app.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/models/vehicle.dart';

import 'support/test_services.dart';
import 'support/ui.dart';

final t0 = DateTime.utc(2026, 12, 10, 8, 30);

ObdSample rpm(DateTime at) => ObdSample(
  parameter: ObdParameter.rpm,
  value: 800,
  status: ObdSampleStatus.valid,
  requestedAt: at,
  receivedAt: at.add(const Duration(milliseconds: 40)),
  latencyMs: 40,
  source: '7E8',
);

/// Adds the Civic and one finished trip, before the app is shown.
Future<(AppServices, Vehicle, Trip)> seeded({
  Duration length = const Duration(seconds: 100),
  int acEvents = 0,
  double? restingVoltage,
  bool finished = true,
  List<List<String>>? shared,
}) async {
  final services = await testServices(shared: shared);
  final car = await services.session.addVehicle(civicDraft);
  var trip = await services.trips.start(
    TripStart(
      vehicleId: car.id,
      adapterName: 'OBDII',
      supportedPids: const [0x0C],
      startedAt: t0,
      tzOffsetMin: 300,
      appVersion: '0.3.0',
      restingVoltageV: restingVoltage,
      restingVoltageAt: restingVoltage == null
          ? null
          : t0.subtract(const Duration(minutes: 1)),
    ),
  );
  await services.trips.appendSamples(trip.id, [
    for (var i = 0; i < 10; i++) rpm(t0.add(Duration(seconds: i * 10))),
  ]);
  for (var i = 0; i < acEvents; i++) {
    await services.trips.addEvent(
      trip.id,
      TripEvent(
        at: t0.add(Duration(seconds: i)),
        type: TripEventType.ac,
        value: i.isEven ? 'on' : 'off',
      ),
    );
  }
  if (finished) {
    trip = await services.trips.finish(
      trip.id,
      endedAt: t0.add(length),
      reason: TripEndReason.engineOff,
    );
    await services.db.update(
      'trips',
      {'distance_km': 12.34},
      where: 'id = ?',
      whereArgs: [trip.id],
    );
  }
  return (services, car, trip);
}

Future<void> openTrips(WidgetTester tester, AppServices services) async {
  await tester.pumpWidget(PulseDriveApp(services: services));
  await tester.tap(find.text('Trips').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('trips list shows a finished trip with distance and AC count', (
    tester,
  ) async {
    final (services, _, _) = await seeded(acEvents: 2);
    await openTrips(tester, services);
    expect(find.text('10 Dec 2026, 13:30'), findsOneWidget);
    expect(find.textContaining('12.3 km'), findsOneWidget);
    expect(find.textContaining('2 AC changes'), findsOneWidget);
    expect(find.textContaining('Storage used'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('empty trips list explains how to record', (tester) async {
    final services = await testServices();
    await openTrips(tester, services);
    expect(find.text('No trips yet'), findsOneWidget);
    expect(
      find.text('Connect in the car and start the engine.'),
      findsOneWidget,
    );
    await finish(tester, services);
  });

  testWidgets('short and interrupted chips appear', (tester) async {
    final (services, car, _) = await seeded(
      length: const Duration(seconds: 30),
    );
    await services.trips.start(
      TripStart(
        vehicleId: car.id,
        adapterName: 'OBDII',
        supportedPids: const [0x0C],
        startedAt: t0.add(const Duration(hours: 1)),
        tzOffsetMin: 300,
        appVersion: '0.3.0',
      ),
    );
    await services.trips.recoverInterrupted();
    await openTrips(tester, services);
    expect(find.text('Short'), findsWidgets);
    expect(find.text('Interrupted'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('detail shows resting voltage and per-PID rate', (tester) async {
    final (services, _, _) = await seeded(restingVoltage: 12.43);
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    expect(find.text('12.43 V'), findsOneWidget);
    expect(find.text('Engine RPM'), findsOneWidget);
    expect(find.text('10 readings · 100% valid · every 10 s'), findsOneWidget);
    expect(find.text('Readings look fine'), findsOneWidget);
    expect(find.text('Engine stopped'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('detail says when resting voltage was not measured', (
    tester,
  ) async {
    final (services, _, _) = await seeded();
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    expect(
      find.text('Not measured, ignition was on at connect'),
      findsOneWidget,
    );
    expect(find.text('Not recorded'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('tag and note are saved', (tester) async {
    final (services, _, trip) = await seeded();
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Normal'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('trip-detail')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Normal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('After repair').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'new spark plugs');
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = await services.trips.trip(trip.id);
    expect(saved.tag, TripTag.afterRepair);
    expect(saved.note, 'new spark plugs');
    await finish(tester, services);
  });

  testWidgets('delete asks for confirmation then removes the trip', (
    tester,
  ) async {
    final (services, _, _) = await seeded();
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Delete'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('trip-detail')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete this trip and its readings?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await services.trips.list(), isEmpty);
    expect(find.text('No trips yet'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('export calls share with two files', (tester) async {
    final shared = <List<String>>[];
    final (services, _, _) = await seeded(shared: shared);
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Export CSV'),
      200,
      scrollable: find
          .descendant(
            of: find.byKey(const Key('trip-detail')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export CSV'));
    await tester.pumpAndSettle();
    expect(shared.single, hasLength(2));
    expect(shared.single.first, endsWith('Civic_2026-12-10_1330_raw.csv'));
    await finish(tester, services);
  });

  testWidgets('deleting a car with trips is refused with the count', (
    tester,
  ) async {
    final (services, _, _) = await seeded();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('My cars'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete car'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete its 1 trip first'), findsOneWidget);
    expect(services.session.vehicles, hasLength(1));
    await finish(tester, services);
  });

  testWidgets('export all shares the finished trips of a car', (tester) async {
    final shared = <List<String>>[];
    final (services, _, _) = await seeded(shared: shared);
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export all trips'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Civic').last);
    await tester.pumpAndSettle();
    expect(find.text('Shared 1 trip'), findsOneWidget);
    expect(shared.single, hasLength(2));
    await finish(tester, services);
  });

  testWidgets('detail shows engine light line', (tester) async {
    final (services, _, trip) = await seeded();
    await services.trips.setScan(
      trip.id,
      DtcScan(
        milOn: true,
        dtcCount: 1,
        stored: const ['P0133'],
        pending: const [],
        at: t0,
      ),
    );
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    expect(find.text('Engine light: ON · P0133'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('detail says when the engine light was not checked', (
    tester,
  ) async {
    final (services, _, _) = await seeded();
    await openTrips(tester, services);
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    expect(find.text('Not checked'), findsOneWidget);
    await finish(tester, services);
  });
}
