import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/core/widgets/car_photo.dart';
import 'package:pulsedrive/main.dart';

import '../support/fake_auth.dart';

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

void main() {
  testWidgets('screens', skip: !_enabled, (tester) async {
    await tester.runAsync(() async {
      await _font('Inter', [
        for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
          'assets/fonts/Inter-$w.ttf',
      ]);
      if (_urduFont != '') await _font('Urdu', [_urduFont]);
      final root = Platform.environment['FLUTTER_ROOT'];
      await _font('MaterialIcons', [
        '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ]);
    });
    tester.view.physicalSize = const Size(390 * 2, 844 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final auth = FakeAuthService();
    await tester.pumpWidget(PulseDriveApp(auth: auth));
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
    await tester.tap(find.text('Radiator fan may be weak'));
    await shot('alert');
    await back();
    await tab('Live');
    await shot('live');
    await tab('Health');
    await shot('health');
    await tab('Trips');
    await shot('trips');
    await tester.tap(find.text('Today, 8:10 AM'));
    await shot('trip');
    await back();
    await tab('Profile');
    await tester.tap(find.text('اردو'));
    await shot('profile');
    await tab('Home');
    await tester.tap(find.text('ریڈی ایٹر کا پنکھا کمزور ہو سکتا ہے'));
    await shot('alert_urdu');
  });
}
