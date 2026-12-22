import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/app.dart';
import 'package:pulsedrive/core/app_services.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';

import '../support/fake_auth.dart';
import '../support/test_services.dart';
import '../support/ui.dart';

Future<AppServices> openApp(WidgetTester tester, FakeAuthService auth) async {
  final services = await testServices(auth: auth);
  await tester.pumpWidget(PulseDriveApp(services: services));
  await tester.pumpAndSettle();
  return services;
}

Finder field(String label) => find.widgetWithText(TextFormField, label);

Future<void> logIn(WidgetTester tester, String email, String password) async {
  await tester.enterText(field('Email'), email);
  await tester.enterText(field('Password'), password);
  await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('logged out: the app opens on the login screen', (tester) async {
    final services = await openApp(tester, FakeAuthService());
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('Fault families'), findsNothing);
    await finish(tester, services);
  });

  testWidgets('a saved session opens straight on the dashboard', (
    tester,
  ) async {
    final auth = FakeAuthService(
      signedIn: const AuthUser(id: '1', email: 'saad@example.com'),
    )..offline = true;
    final services = await openApp(tester, auth);
    expect(find.text('Fault families'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('E10-US1-TC1: sign up, confirm the code, land on home', (
    tester,
  ) async {
    final auth = FakeAuthService();
    final services = await openApp(tester, auth);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Create account'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Email'), 'saad@example.com');
    await tester.enterText(field('Password'), 'longpass1');
    await tester.enterText(field('Repeat password'), 'longpass1');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(find.textContaining('6-digit code to saad@example.com'), findsOne);
    await tester.enterText(field('Code'), '000000');
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('The code is wrong or has expired.'), findsOneWidget);
    expect(auth.user, isNull);

    await tester.enterText(field('Code'), FakeAuthService.code);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(auth.user?.email, 'saad@example.com');
    expect(find.text('Fault families'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);

    // Log out and back in with the same details.
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    expect(find.text('saad@example.com'), findsOneWidget);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Log out'));
    await tester.pumpAndSettle();
    expect(auth.user, isNull);
    expect(find.text('Create account'), findsOneWidget);

    await logIn(tester, 'saad@example.com', 'longpass1');
    expect(find.text('Fault families'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('E10-US1-TC2: wrong password is refused with a clear error', (
    tester,
  ) async {
    final auth = FakeAuthService()..passwords['saad@example.com'] = 'rightpass';
    final services = await openApp(tester, auth);
    await logIn(tester, 'saad@example.com', 'wrongpass');
    expect(find.text('Email or password is wrong.'), findsOneWidget);
    expect(auth.user, isNull);
    expect(find.text('Fault families'), findsNothing);
    await finish(tester, services);
  });

  testWidgets('forms reject a bad email and a short password', (tester) async {
    final auth = FakeAuthService();
    final services = await openApp(tester, auth);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Create account'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Email'), 'not-an-email');
    await tester.enterText(field('Password'), 'short');
    await tester.enterText(field('Repeat password'), 'other');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(auth.passwords, isEmpty);
    await finish(tester, services);
  });

  testWidgets('no internet: login shows the connection error', (tester) async {
    final auth = FakeAuthService()..offline = true;
    final services = await openApp(tester, auth);
    await logIn(tester, 'saad@example.com', 'whatever1');
    expect(find.textContaining('No internet'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('unconfirmed account goes to the code screen on login', (
    tester,
  ) async {
    final auth = FakeAuthService()
      ..passwords['saad@example.com'] = 'longpass1'
      ..unconfirmed.add('saad@example.com');
    final services = await openApp(tester, auth);
    await logIn(tester, 'saad@example.com', 'longpass1');
    expect(find.text('Confirm email'), findsOneWidget);
    await tester.enterText(field('Code'), FakeAuthService.code);
    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Fault families'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('E10-US5-TC1: reset the password with the emailed code', (
    tester,
  ) async {
    final auth = FakeAuthService()..passwords['saad@example.com'] = 'oldpass12';
    final services = await openApp(tester, auth);
    await tester.enterText(field('Email'), 'saad@example.com');
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
    await tester.pumpAndSettle();
    expect(auth.sentCodes, ['saad@example.com']);

    await tester.enterText(field('Code'), FakeAuthService.code);
    await tester.enterText(field('New password'), 'newpass12');
    await tester.enterText(field('Repeat new password'), 'newpass12');
    await tester.tap(find.widgetWithText(FilledButton, 'Set new password'));
    await tester.pumpAndSettle();
    expect(find.text('Fault families'), findsOneWidget);
    expect(auth.passwords['saad@example.com'], 'newpass12');

    // The new password works on the next log-in, the old one does not.
    await auth.signOut();
    await tester.pumpAndSettle();
    await logIn(tester, 'saad@example.com', 'oldpass12');
    expect(find.text('Email or password is wrong.'), findsOneWidget);
    await logIn(tester, 'saad@example.com', 'newpass12');
    expect(find.text('Fault families'), findsOneWidget);
    await finish(tester, services);
  });

  testWidgets('without Supabase keys the app skips login', (tester) async {
    final services = await testServices();
    await tester.pumpWidget(PulseDriveApp(services: services));
    await tester.pumpAndSettle();
    expect(find.text('Fault families'), findsOneWidget);
    await tester.tap(find.text('More').last);
    await tester.pumpAndSettle();
    expect(find.text('Not set up in this build'), findsOneWidget);
    await finish(tester, services);
  });
}
