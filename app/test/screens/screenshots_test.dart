import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/core/widgets/car_photo.dart';
import 'package:pulsedrive/main.dart';
import 'package:pulsedrive/models/obd.dart';
import 'package:pulsedrive/models/trip.dart';
import 'package:pulsedrive/services/health/demo_car.dart';
import 'package:pulsedrive/services/obd/simulated_car.dart';

import '../support/fake_auth.dart';
import '../support/test_services.dart';
import '../support/ui.dart';

/// Draws the review screenshots. Skipped in normal runs, because text renders a
/// little differently on each computer.
const _enabled = bool.fromEnvironment('SCREENSHOTS');

/// A font file with Urdu letters, for screenshots only. Phones have their own.
const _urduFont = String.fromEnvironment('URDU_FONT');

Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    loader.addFont(
      Future.value(ByteData.sublistView(File(path).readAsBytesSync())),
    );
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  await _font('Inter', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/Inter-$w.ttf',
  ]);
  if (_urduFont != '') await _font('Urdu', [_urduFont]);
  final root = Platform.environment['FLUTTER_ROOT'];
  await _font('MaterialIcons', [
    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

void main() {
  testWidgets('screens', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final auth = FakeAuthService();
    await pumpApp(tester, auth: auth);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage(CarPhoto.asset),
        tester.element(find.byType(MaterialApp)),
      ),
    );

    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$name.png'),
      );
    }

    Future<void> tab(String name) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(name),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }

    final navigator = find.byType(Navigator).first;
    await shot('login');
    await tester.tap(find.text('Log in').last);
    await shot('login_errors');
    await tester.tap(find.text('Register'));
    await shot('register');
    await tester.tap(find.text('Log in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'saad@example.com');
    await tester.tap(find.text('Send code'));
    await shot('reset');
    tester.state<NavigatorState>(navigator).pop();
    await tester.pumpAndSettle();
    await auth.signUp(email: 'saad@example.com', password: 'longpass1');
    await auth.confirmSignUp(
      email: 'saad@example.com',
      code: FakeAuthService.code,
    );
    await shot('home');
    await tab('Live');
    await shot('live');
    await tab('Health');
    await shot('health');
    await tester.tap(find.text('Cooling'));
    await shot('health_detail');
    await back();
    await tab('Trips');
    await shot('trips');
    await tester.tap(find.text('Today, 8:10 AM'));
    await shot('trip');
    await back();
    await tab('Profile');
    await tester.tap(find.text('اردو'));
    await shot('profile');
    await tab('Home');
    await shot('home_urdu');
  });

  testWidgets('screens with a car', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.runAsync(
      () => precacheImage(
        const AssetImage(CarPhoto.asset),
        tester.element(find.byType(MaterialApp)),
      ),
    );
    Future<void> shot(String name) async {
      await tester.pump(const Duration(seconds: 2));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$name.png'),
      );
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> tab(String name) => tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(name),
      ),
    );

    await tester.pumpAndSettle();
    await tap(find.text('Connect'));
    await shot('car_add');
    await services.session.addVehicle(civicDraft);
    await shot('connect_choose');
    await _drive(services);
    await tap(find.text('OBDII'));
    await pumpUntil(tester, () => services.recorder.current != null);
    await shot('connect_done');
    await tester.tapAt(const Offset(200, 20));
    await tester.pump(const Duration(seconds: 1));
    await shot('home_recording');
    await tab('Live');
    await shot('live_real');
    await tab('Health');
    await shot('health_real');
    await tab('Trips');
    await shot('trips_real');
    await tap(find.text('10 Dec 2026, 13:30'));
    await shot('trip_real');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -560));
    await shot('trip_real_graphs');
    await tap(find.byType(BackButton));
    await tab('Profile');
    await shot('profile_real');
    await tab('Home');
    await tester.ensureVisible(find.text('Trouble codes'));
    await tester.pump();
    await tap(find.text('Trouble codes'));
    await shot('codes_real');
    await finish(tester, services);
  });

  testWidgets('learning screens', skip: !_enabled, (tester) async {
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final services = await pumpApp(tester);
    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/$name.png'),
      );
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tester.runAsync(() async {
      await precacheImage(
        const AssetImage(CarPhoto.asset),
        tester.element(find.byType(MaterialApp)),
      );
      final car = await services.session.addVehicle(demoCarDraft);
      await addDemoDrives(services.trips, car.id, count: 3);
      await services.learning.refresh();
    });
    await shot('learning_home');
    await tap(find.text('Health').last);
    await shot('learning_health');
    await tester.runAsync(() async {
      final car = services.session.selected!.id;
      await addDemoDrives(services.trips, car, count: 9);
      final trips = await services.trips.list(vehicleId: car);
      await services.trips.updateNotes(trips.first.id, tag: TripTag.knownFault);
      await services.learning.refresh();
    });
    await shot('learnt_health');
    await tap(find.text('Cooling'));
    await shot('learnt_cooling');
    await tap(find.text('Highway'));
    await tap(find.text('AC off'));
    await shot('learnt_cooling_other');
    await tester.drag(find.byType(Slider), const Offset(300, 0));
    await shot('learnt_cooling_unknown');
    await tap(find.byType(BackButton));
    await tap(find.text('Home').last);
    await shot('learnt_home');
  });
}

/// Six minutes over the simulated car's route, for the trip screens.
Future<void> _drive(AppServices services) async {
  final start = DateTime.utc(2026, 12, 10, 8, 30);
  final trip = await services.trips.start(
    TripStart(
      vehicleId: services.session.selected!.id,
      adapterName: SimulatedCar.device.name,
      supportedPids: const [0x0C, 0x0D, 0x05],
      startedAt: start,
      tzOffsetMin: 300,
      appVersion: '1.0.0',
    ),
  );
  ObdSample at(ObdParameter p, int s, double v) => ObdSample(
    parameter: p,
    value: v,
    status: ObdSampleStatus.valid,
    requestedAt: start.add(Duration(seconds: s)),
    receivedAt: start.add(Duration(seconds: s)),
    latencyMs: 40,
  );
  await services.trips.appendSamples(trip.id, [
    for (var s = 0; s < 360; s++) ...[
      at(ObdParameter.speed, s, SimulatedCar.speedAt(s + 6)),
      at(ObdParameter.rpm, s, SimulatedCar.rpmAt(s + 6)),
      if (s.isEven) ...[
        at(ObdParameter.coolant, s, 90 - 55 * math.exp(-s / 90)),
        at(ObdParameter.batteryVoltage, s, 14.1 + .1 * math.sin(s / 20)),
      ],
    ],
  ]);
  for (final (s, state) in const [
    (0, 'idling'),
    (20, 'cityCruising'),
    (70, 'idling'),
    (95, 'accelerating'),
    (115, 'highwayCruising'),
    (165, 'decelerating'),
    (180, 'idling'),
    (200, 'cityCruising'),
    (250, 'idling'),
    (295, 'highwayCruising'),
  ]) {
    await services.trips.addEvent(
      trip.id,
      TripEvent(
        at: start.add(Duration(seconds: s)),
        type: TripEventType.state,
        value: state,
      ),
    );
  }
  await services.trips.updateNotes(trip.id, tag: TripTag.test);
  await services.trips.finish(
    trip.id,
    endedAt: start.add(const Duration(minutes: 6)),
    reason: TripEndReason.engineOff,
  );
}
