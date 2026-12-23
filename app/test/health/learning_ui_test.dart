import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/models/health.dart';
import 'package:pulsedrive/services/health/checks.dart';
import 'package:pulsedrive/services/health/demo_car.dart';
import 'package:pulsedrive/services/health/learning.dart';
import 'package:pulsedrive/features/health/learning_view.dart';

import '../support/ui.dart';

Future<void> open(WidgetTester tester, String tab) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)),
  );
  await tester.pumpAndSettle();
}

/// The app with a demo car that has [drives] drives, on the Health tab.
Future<AppServices> demo(WidgetTester tester, int drives) async {
  final s = await pumpApp(tester);
  await tester.runAsync(() async {
    final car = await s.session.addVehicle(demoCarDraft);
    await addDemoDrives(s.trips, car.id, count: drives);
    await s.learning.refresh();
  });
  await tester.pumpAndSettle();
  await open(tester, 'Health');
  return s;
}

/// Learning started inside `runAsync` goes on in real time, and what a tap starts
/// goes on in the test's fake time, so this moves both.
Future<void> workUntil(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 300 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> openFamily(WidgetTester tester, FaultFamily family) async {
  await tester.scrollUntilVisible(
    find.text(family.label.en),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(family.label.en));
  await tester.pumpAndSettle();
}

void main() {
  test('progress never says one hundred percent before it is learnt', () {
    final coverage = Coverage()
      ..days.addAll(['1', '2', '3'])
      ..minutes = 80
      ..idle = 40
      ..city = 40
      ..highway = 40;
    final car = CarLearning(
      coverage: {for (final f in FaultFamily.values) f: coverage},
      blocked: const {},
      checks: {for (final c in Check.values) c: CheckLearning(c)},
      drives: 4,
    );
    final view = familyView(car, FaultFamily.fuel);
    expect(view.state, HealthState.learning);
    expect(view.learning!.fraction, .99);
    expect(view.learning!.next.en, contains('does not report'));
  });

  test('the next step names what is missing', () {
    final coverage = Coverage()
      ..days.addAll(['1', '2'])
      ..minutes = 41
      ..idle = 40
      ..city = 40;
    expect(
      nextStep(coverage, null).en,
      'Next: drive on 1 more day, include a highway',
    );
  });

  testWidgets('a demo car learns while its days are added', (tester) async {
    await demo(tester, 3);
    expect(find.text('Demo car with pretend drives'), findsOneWidget);
    expect(find.text('Still learning'), findsWidgets);
    expect(find.textContaining('Learnt from'), findsNothing);
    for (var day = 0; day < 2; day++) {
      await tester.tap(find.text('Drive one more day'));
      await workUntil(
        tester,
        () =>
            find
                .textContaining('${5 + 2 * day} drives so far')
                .evaluate()
                .isNotEmpty &&
            find.text('Drive one more day').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('7 drives so far'), findsOneWidget);
    expect(find.textContaining('Learnt from'), findsWidgets);
  });

  testWidgets('normal moves with the conditions, and stops where the car was '
      'not driven', (tester) async {
    final s = await demo(tester, 12);
    await openFamily(tester, FaultFamily.idle);
    final base = s.learning.learning!.checks[Check.idle]!.baseline!;
    String shown() => tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere((t) => t.endsWith('rpm') && t.contains(' to '));

    await tester.tap(find.text('AC on'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AC off'));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    // Far left is colder than any drive.
    await tester.drag(slider, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('Not learnt yet'), findsOneWidget);
    final range = base.ambientRange!;
    final widget = tester.widget<Slider>(slider);
    widget.onChanged!(range.$1 + 1);
    await tester.pumpAndSettle();
    final off = shown();
    widget.onChanged!(range.$2 - 1);
    await tester.pumpAndSettle();
    await tester.tap(find.text('AC on'));
    await tester.pumpAndSettle();
    expect(shown(), isNot(off));
  });

  testWidgets('learning again asks first and can be undone', (tester) async {
    final s = await demo(tester, 12);
    await openFamily(tester, FaultFamily.battery);
    final button = find.text('Learn again after a repair');
    await tester.scrollUntilVisible(
      button,
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Learn again'));
    await workUntil(
      tester,
      () => !s.learning.learning!.main(FaultFamily.battery).learnt,
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('Not started yet'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Undo'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('Learning again since'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await workUntil(
      tester,
      () => s.learning.learning!.main(FaultFamily.battery).learnt,
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.textContaining('Learnt from'), findsOneWidget);
  });

  testWidgets('the demo car is added and removed in My cars', (tester) async {
    final s = await pumpApp(tester);
    await open(tester, 'Profile');
    await tester.tap(find.text('My cars'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try a demo car'));
    await workUntil(tester, () => s.learning.drives.length == 3);
    await tester.pumpAndSettle();
    expect(s.session.selected!.demo, isTrue);
    expect(find.text('Try a demo car'), findsNothing);
    await tester.tap(find.byTooltip('Remove the demo car'));
    await workUntil(tester, () => s.session.vehicles.isEmpty);
    await tester.pumpAndSettle();
    expect(s.session.vehicles, isEmpty);
  });

  testWidgets('learning screens fit a small phone with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final s = await demo(tester, 12);
    for (final f in FaultFamily.values) {
      expect(tester.takeException(), isNull);
      await openFamily(tester, f);
      await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: f.name);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }
    expect(s.learning.failed, isFalse);
  });
}
