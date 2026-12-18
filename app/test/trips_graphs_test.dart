import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/app.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';

import 'support/test_services.dart';
import 'support/ui.dart';

final t0 = DateTime.utc(2026, 12, 10, 8, 30);

ObdSample reading(
  ObdParameter p,
  int second,
  double? value, {
  ObdSampleStatus status = ObdSampleStatus.valid,
}) {
  final at = t0.add(Duration(seconds: second));
  return ObdSample(
    parameter: p,
    value: value,
    status: status,
    requestedAt: at,
    receivedAt: at,
    latencyMs: 40,
    source: '7E8',
  );
}

/// One finished trip with RPM every second and coolant every 2 s.
Future<AppServices> tripWith(List<ObdSample> extra) async {
  final services = await testServices();
  final car = await services.session.addVehicle(civicDraft);
  final trip = await services.trips.start(
    TripStart(
      vehicleId: car.id,
      adapterName: 'OBDII',
      supportedPids: const [0x0C, 0x05],
      startedAt: t0,
      tzOffsetMin: 300,
      appVersion: '0.5.0',
    ),
  );
  await services.trips.appendSamples(trip.id, [
    for (var i = 0; i < 120; i++) reading(ObdParameter.rpm, i, 800 + i % 5),
    ...extra,
  ]);
  await services.trips.finish(
    trip.id,
    endedAt: t0.add(const Duration(seconds: 120)),
    reason: TripEndReason.engineOff,
  );
  return services;
}

List<ObdSample> coolant({bool withSensorError = false}) => [
  for (var i = 0; i < 60; i++)
    reading(
      ObdParameter.coolant,
      i * 2,
      withSensorError && i == 30 ? -40 : 80 + i / 10,
    ),
];

Future<void> openTrip(WidgetTester tester, AppServices services) async {
  await tester.pumpWidget(PulseDriveApp(services: services));
  await tester.tap(find.text('Trips').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('10 Dec 2026, 13:30'));
  await tester.pumpAndSettle();
}

Future<void> scrollTo(WidgetTester tester, Finder finder) => tester
    .scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);

/// Brings the Graphs button to the middle of the screen and taps it.
Future<void> openGraphs(WidgetTester tester) async {
  final button = find.byKey(const Key('open-graphs'));
  await scrollTo(tester, button);
  await tester.ensureVisible(button);
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a clean trip says the readings look fine', (tester) async {
    final services = await tripWith(coolant());
    await openTrip(tester, services);
    await scrollTo(tester, find.text('Readings look fine'));
    expect(find.text('Readings look fine'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    await finish(tester, services);
  });

  testWidgets('a sensor error is flagged on its signal', (tester) async {
    final services = await tripWith(coolant(withSensorError: true));
    await openTrip(tester, services);
    await scrollTo(tester, find.text('1 signal needs a look'));
    expect(find.text('1 signal needs a look'), findsOneWidget);
    expect(
      find.text('60 readings · 98% valid · every 2 s · 1 suspicious'),
      findsOneWidget,
    );
    await finish(tester, services);
  });

  testWidgets('Graphs opens with the flagged signal selected', (tester) async {
    final services = await tripWith(coolant(withSensorError: true));
    await openTrip(tester, services);
    await openGraphs(tester);
    expect(find.text('Graphs'), findsOneWidget);
    expect(find.byKey(const Key('chart-coolant')), findsOneWidget);
    expect(find.byKey(const Key('chart-rpm')), findsNothing);
    expect(find.textContaining('1 suspicious'), findsWidgets);
    await tester.tap(find.widgetWithText(FilterChip, 'Engine RPM'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chart-rpm')), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('a signal with no valid readings says so', (tester) async {
    final services = await tripWith([
      for (var i = 0; i < 10; i++)
        reading(ObdParameter.maf, i * 2, null, status: ObdSampleStatus.noData),
    ]);
    await openTrip(tester, services);
    await scrollTo(tester, find.text('10 readings · no valid readings'));
    expect(find.text('10 readings · no valid readings'), findsOneWidget);
    await openGraphs(tester);
    expect(find.byKey(const Key('chart-maf')), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('an old trip without state events says Not recorded, no band', (
    tester,
  ) async {
    final services = await tripWith(coolant());
    await openTrip(tester, services);
    await scrollTo(
      tester,
      find.text('Not recorded (trip from before version 0.6).'),
    );
    expect(
      find.text('Not recorded (trip from before version 0.6).'),
      findsOneWidget,
    );
    await openGraphs(tester);
    expect(find.byKey(const Key('state-band')), findsNothing);
    await finish(tester, services);
  });

  testWidgets('Graphs shows the driving-state band with a legend', (
    tester,
  ) async {
    final services = await tripWith(coolant());
    final trip = (await services.trips.list()).single;
    await services.trips.addEvent(
      trip.id,
      TripEvent(at: t0, type: TripEventType.state, value: 'idling'),
    );
    await services.trips.addEvent(
      trip.id,
      TripEvent(
        at: t0.add(const Duration(seconds: 40)),
        type: TripEventType.state,
        value: 'cityCruising',
      ),
    );
    await openTrip(tester, services);
    await openGraphs(tester);
    await scrollTo(tester, find.byKey(const Key('state-band')));
    expect(find.byKey(const Key('state-band')), findsOneWidget);
    expect(find.text('Idling'), findsOneWidget);
    expect(find.text('City'), findsOneWidget);
    expect(find.text('Highway'), findsNothing);
    await finish(tester, services);
  });
}
