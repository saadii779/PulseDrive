import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/app_state.dart';
import 'package:pulsedrive/core/widgets/car_photo.dart';
import 'package:pulsedrive/core/widgets/gauge.dart';
import 'package:pulsedrive/data/sample_data.dart';
import 'package:pulsedrive/main.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';
import 'package:pulsedrive/models/health.dart';

Future<void> open(WidgetTester tester, String tab) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every tab says its numbers are sample data', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    for (final tab in ['Home', 'Live', 'Health', 'Trips', 'Profile']) {
      await open(tester, tab);
      expect(find.text('Sample data, not from a car'), findsOneWidget);
    }
  });

  testWidgets('AC is unknown until someone taps it', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await open(tester, 'Live');
    expect(find.text('Is the AC on?'), findsOneWidget);
    await tester.tap(find.text('On'));
    await tester.pumpAndSettle();
    expect(find.text('Is the AC on?'), findsNothing);
    final scope = tester.widget<AppScope>(find.byType(AppScope));
    expect(scope.notifier!.ac, AcState.on);
  });

  testWidgets('an alert opens with its next step and evidence', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Radiator fan may be weak'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Radiator fan may be weak'));
    await tester.pumpAndSettle();
    expect(find.text('What to do'), findsOneWidget);
    expect(find.text('Difference from normal, trip by trip'), findsOneWidget);
  });

  testWidgets('alerts switch to Urdu, right to left', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await open(tester, 'Profile');
    await tester.tap(find.text('اردو'));
    await tester.pumpAndSettle();
    await open(tester, 'Home');
    final title = SampleData.of(FaultFamily.cooling).alert!.title.ur;
    final widget = tester.widget<Text>(find.text(title));
    expect(widget.textDirection, TextDirection.rtl);
  });

  testWidgets('Connect says the car link is not built yet', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.textContaining('only shows the screens'), findsOneWidget);
  });

  testWidgets('back returns to Home before leaving the app', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await open(tester, 'Trips');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Connect'), findsOneWidget);
  });

  testWidgets('a gauge without a reading shows dashes, not zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: SizedBox(
            width: 200,
            child: Gauge(
              label: 'Speed',
              unit: 'km/h',
              value: null,
              maximum: 240,
            ),
          ),
        ),
      ),
    );
    expect(find.text('--'), findsOneWidget);
    expect(find.text('0'), findsNothing);
  });

  testWidgets('each part of the ring opens its own system', (tester) async {
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await tester.pumpAndSettle();
    for (final (label, detail) in [
      ('Battery', 'Charging as usual'),
      ('Fuel mixture', 'Still learning this car'),
      ('Idle', 'Steady as usual'),
      ('Cooling', 'Radiator fan may be weak'),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.byType(BackButton), findsOneWidget);
      expect(find.text(detail), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('the car drives in once, not on every visit to Home', (
    tester,
  ) async {
    bool arrives() => tester.widget<CarPhoto>(find.byType(CarPhoto)).arrive;
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await tester.pumpAndSettle();
    expect(arrives(), isTrue);
    await tester.tap(find.text('Live'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(arrives(), isFalse);
  });

  testWidgets('with animations off nothing moves', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a moving needle never shows a made-up number', (tester) async {
    Widget gauge(double value) => MaterialApp(
      home: Center(
        child: SizedBox(
          width: 200,
          child: Gauge(
            label: 'Speed',
            unit: 'km/h',
            value: value,
            maximum: 240,
          ),
        ),
      ),
    );
    await tester.pumpWidget(gauge(18));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('18'), findsOneWidget);
    await tester.pumpWidget(gauge(90));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('90'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('screens fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(PulseDriveApp(auth: DisabledAuthService()));
    for (final tab in ['Home', 'Live', 'Health', 'Trips', 'Profile']) {
      await open(tester, tab);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  test('learning needs both days and minutes', () {
    const missing = Bi('', '');
    expect(
      const LearningProgress(days: 9, minutes: 0, missing: missing).fraction,
      .5,
    );
    expect(
      const LearningProgress(days: 3, minutes: 60, missing: missing).fraction,
      1,
    );
  });
}
