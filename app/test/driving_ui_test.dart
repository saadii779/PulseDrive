import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/app.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/driving/driving_state.dart';

import 'support/fake_car.dart';
import 'support/test_services.dart';
import 'support/ui.dart';

const window = Duration(milliseconds: 400);

Future<AppServices> connected(WidgetTester tester, FakeCar car) async {
  final services = await testServices(car: car, stateWindow: window);
  await services.session.addVehicle(civicDraft);
  await tester.pumpWidget(PulseDriveApp(services: services));
  await tester.tap(find.text('Connect adapter'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('OBDII'));
  await pumpUntil(tester, () => services.obd.isConnected);
  return services;
}

void main() {
  testWidgets('the live card shows the state; buttons only while recording', (
    tester,
  ) async {
    final car = FakeCar()..rpm = 0; // engine off: no trip
    final services = await connected(tester, car);
    await pumpUntil(
      tester,
      () => services.recorder.drivingState.window != null,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('driving-state-card')), findsOneWidget);
    expect(find.byKey(const Key('state-wrong')), findsNothing);

    car.rpm = 1726; // engine starts: a trip and City at 50 km/h
    await pumpUntil(
      tester,
      () =>
          services.recorder.isRecording &&
          services.recorder.drivingState.state == DrivingState.cityCruising,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.descendant(
        of: find.byKey(const Key('driving-state-card')),
        matching: find.text('City'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const Key('state-correct')), findsOneWidget);
    expect(find.byKey(const Key('state-wrong')), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('both buttons wait until there is a state to judge', (
    tester,
  ) async {
    // Default 5 s windows: the first trip seconds still say Reading…
    final services = await testServices(car: FakeCar());
    await services.session.addVehicle(civicDraft);
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('Connect adapter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OBDII'));
    await pumpUntil(tester, () => services.recorder.isRecording);
    await tester.pump(const Duration(milliseconds: 100));
    expect(services.recorder.drivingState.state, DrivingState.reading);
    for (final key in ['state-correct', 'state-wrong']) {
      final button = tester.widget<ButtonStyleButton>(find.byKey(Key(key)));
      expect(button.onPressed, isNull, reason: key);
    }
    await finish(tester, services);
  });

  testWidgets('Wrong → Highway saves a passenger label', (tester) async {
    final services = await connected(tester, FakeCar());
    await pumpUntil(
      tester,
      () =>
          services.recorder.isRecording &&
          services.recorder.drivingState.state == DrivingState.cityCruising,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.ensureVisible(find.byKey(const Key('state-wrong')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('state-wrong')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.ensureVisible(find.byKey(const Key('actual-highwayCruising')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('actual-highwayCruising')));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.runAsync(services.recorder.flush);
    final labels = [
      for (final e in await services.trips.events(
        services.recorder.current!.id,
      ))
        if (e.type == TripEventType.label) e.value,
    ];
    expect(labels.single, 'shown=cityCruising;actual=highwayCruising');
    await finish(tester, services);
  });

  testWidgets('trip detail sums time per state and passenger checks', (
    tester,
  ) async {
    final services = await testServices();
    final car = await services.session.addVehicle(civicDraft);
    final t0 = DateTime.utc(2026, 12, 10, 8, 30);
    final trip = await services.trips.start(
      TripStart(
        vehicleId: car.id,
        adapterName: 'OBDII',
        supportedPids: const [0x0C, 0x0D],
        startedAt: t0,
        tzOffsetMin: 300,
        appVersion: '0.6.0',
      ),
    );
    await services.trips.appendSamples(trip.id, [
      for (var i = 0; i < 300; i++)
        ObdSample(
          parameter: ObdParameter.speed,
          value: 40,
          status: ObdSampleStatus.valid,
          requestedAt: t0.add(Duration(seconds: i)),
          receivedAt: t0.add(Duration(seconds: i)),
          latencyMs: 30,
        ),
    ]);
    for (final e in [
      TripEvent(at: t0, type: TripEventType.state, value: 'idling'),
      TripEvent(
        at: t0.add(const Duration(seconds: 60)),
        type: TripEventType.state,
        value: 'cityCruising',
      ),
      // 60 s with no readings inside the City stretch: not City time.
      TripEvent(
        at: t0.add(const Duration(seconds: 200)),
        type: TripEventType.gapStart,
      ),
      TripEvent(
        at: t0.add(const Duration(seconds: 260)),
        type: TripEventType.gapEnd,
      ),
      TripEvent(
        at: t0.add(const Duration(seconds: 100)),
        type: TripEventType.label,
        value: 'shown=cityCruising;actual=cityCruising',
      ),
      TripEvent(
        at: t0.add(const Duration(seconds: 200)),
        type: TripEventType.label,
        value: 'shown=cityCruising;actual=highwayCruising',
      ),
    ]) {
      await services.trips.addEvent(trip.id, e);
    }
    await services.trips.finish(
      trip.id,
      endedAt: t0.add(const Duration(seconds: 300)),
      reason: TripEndReason.engineOff,
    );
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.tap(find.text('Trips').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 Dec 2026, 13:30'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('2 checked, 1 correct (50%)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('3.0 min (75%)'), findsOneWidget); // City, gap left out
    expect(find.text('1.0 min (25%)'), findsOneWidget); // Idling
    expect(find.text('2 checked, 1 correct (50%)'), findsOneWidget);
    await finish(tester, services);
  });
}
