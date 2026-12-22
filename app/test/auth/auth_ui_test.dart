import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/main.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';

import '../support/fake_auth.dart';

const _email = 'saad@example.com';

Future<void> _open(WidgetTester tester, AuthService auth) async {
  await tester.pumpWidget(PulseDriveApp(auth: auth));
  await tester.pumpAndSettle();
}

Finder _field(String label) => find.widgetWithText(TextFormField, label);
final _home = find.byType(NavigationBar);

Future<void> _press(WidgetTester tester, String label) async {
  final button = find.widgetWithText(FilledButton, label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _logIn(WidgetTester tester, String password) async {
  await tester.enterText(_field('Email'), _email);
  await tester.enterText(_field('Password'), password);
  await _press(tester, 'Log in');
}

void main() {
  testWidgets('logged out: only the login screen is shown', (tester) async {
    await _open(tester, FakeAuthService());
    expect(find.text('Welcome back'), findsOneWidget);
    expect(_home, findsNothing);
  });

  testWidgets('a saved session opens the app without internet', (tester) async {
    final auth = FakeAuthService(
      signedIn: const AuthUser(id: '1', email: _email),
    )..offline = true;
    await _open(tester, auth);
    expect(_home, findsOneWidget);
  });

  testWidgets('E10-US1-TC1: register, confirm, log out, log in again', (
    tester,
  ) async {
    final auth = FakeAuthService();
    await _open(tester, auth);
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Email'), _email);
    await tester.enterText(_field('Password'), 'longpass1');
    await tester.enterText(_field('Repeat password'), 'longpass1');
    await _press(tester, 'Create account');

    expect(find.textContaining('6-digit code to $_email'), findsOneWidget);
    await tester.enterText(_field('6-digit code'), '000000');
    await _press(tester, 'Confirm');
    expect(find.text('The code is wrong or has expired.'), findsOneWidget);
    expect(auth.user, isNull);

    await tester.enterText(_field('6-digit code'), FakeAuthService.code);
    await _press(tester, 'Confirm');
    expect(auth.user?.email, _email);
    expect(_home, findsOneWidget);
    expect(find.byType(BackButton), findsNothing);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text(_email), findsOneWidget);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stay logged in'));
    await tester.pumpAndSettle();
    expect(auth.user, isNotNull);
    await tester.tap(find.text('Log out'));
    await tester.pumpAndSettle();
    await _press(tester, 'Log out');
    expect(auth.user, isNull);
    expect(_home, findsNothing);

    await _logIn(tester, 'longpass1');
    expect(_home, findsOneWidget);
  });

  testWidgets('with email confirmation off, register goes straight in', (
    tester,
  ) async {
    final auth = FakeAuthService()..confirmsEmail = false;
    await _open(tester, auth);
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Email'), _email);
    await tester.enterText(_field('Password'), 'longpass1');
    await tester.enterText(_field('Repeat password'), 'longpass1');
    await _press(tester, 'Create account');
    expect(find.text('Check your email'), findsNothing);
    expect(_home, findsOneWidget);
    expect(auth.sentCodes, isEmpty);
  });

  testWidgets('E10-US1-TC2: a wrong password is refused with a clear error', (
    tester,
  ) async {
    final auth = FakeAuthService()..passwords[_email] = 'rightpass';
    await _open(tester, auth);
    await _logIn(tester, 'wrongpass');
    expect(find.text('Email or password is wrong.'), findsOneWidget);
    expect(_home, findsNothing);
  });

  testWidgets('register rejects a bad email and a short password', (
    tester,
  ) async {
    final auth = FakeAuthService();
    await _open(tester, auth);
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Email'), 'not-an-email');
    await tester.enterText(_field('Password'), 'short');
    await tester.enterText(_field('Repeat password'), 'other');
    await _press(tester, 'Create account');
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(find.text('Passwords do not match'), findsOneWidget);
    expect(auth.passwords, isEmpty);
  });

  testWidgets('switching the form keeps the email and drops the errors', (
    tester,
  ) async {
    await _open(tester, FakeAuthService());
    await tester.enterText(_field('Email'), _email);
    await _press(tester, 'Log in');
    expect(find.text('Enter your password'), findsOneWidget);
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your password'), findsNothing);
    expect(find.text('Use at least 8 characters'), findsNothing);
    expect(find.text(_email), findsOneWidget);
  });

  testWidgets('no internet: log in says so', (tester) async {
    await _open(tester, FakeAuthService()..offline = true);
    await _logIn(tester, 'whatever1');
    expect(find.textContaining('No internet'), findsOneWidget);
  });

  testWidgets('an unconfirmed account goes to the code screen on log in', (
    tester,
  ) async {
    final auth = FakeAuthService()
      ..passwords[_email] = 'longpass1'
      ..unconfirmed.add(_email);
    await _open(tester, auth);
    await _logIn(tester, 'longpass1');
    expect(find.text('Check your email'), findsOneWidget);
    await tester.tap(find.text('Send a new code'));
    await tester.pumpAndSettle();
    expect(auth.sentCodes, [_email]);
    await tester.enterText(_field('6-digit code'), FakeAuthService.code);
    await _press(tester, 'Confirm');
    expect(_home, findsOneWidget);
  });

  testWidgets('E10-US5-TC1: reset the password with the emailed code', (
    tester,
  ) async {
    final auth = FakeAuthService()..passwords[_email] = 'oldpass12';
    await _open(tester, auth);
    await tester.enterText(_field('Email'), _email);
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await _press(tester, 'Send code');
    expect(auth.sentCodes, [_email]);

    await tester.enterText(_field('6-digit code'), FakeAuthService.code);
    await tester.enterText(_field('New password'), 'newpass12');
    await tester.enterText(_field('Repeat new password'), 'newpass12');
    await _press(tester, 'Set new password');
    expect(_home, findsOneWidget);

    await auth.signOut();
    await tester.pumpAndSettle();
    await _logIn(tester, 'oldpass12');
    expect(find.text('Email or password is wrong.'), findsOneWidget);
    await _logIn(tester, 'newpass12');
    expect(_home, findsOneWidget);
  });

  testWidgets('account screens fit a small phone with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await _open(tester, FakeAuthService());
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Register'));
    await tester.pumpAndSettle();
    await _press(tester, 'Create account');
    expect(find.text('Enter your email'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without Supabase keys the app skips login', (tester) async {
    await _open(tester, DisabledAuthService());
    expect(_home, findsOneWidget);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Not set up in this build'), findsOneWidget);
    expect(find.text('Log out'), findsNothing);
  });
}
