import 'package:flutter/foundation.dart';

/// The signed-in account. Only what the app shows or links data to.
@immutable
class AuthUser {
  const AuthUser({required this.id, required this.email});

  final String id;
  final String email;
}

/// A sign-in step failed. [message] is ready to show to the user.
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.needsConfirmation = false});

  final String message;

  /// The account exists but its email is not confirmed yet: ask for the code.
  final bool needsConfirmation;

  @override
  String toString() => 'AuthFailure: $message';
}

/// Account sign-up, log-in and password reset (E10-US1, E10-US5).
///
/// Codes are six-digit numbers sent by email, so no deep link back into the
/// app is needed. The session is kept on the phone, so after the first log-in
/// the app opens without internet, as it must in a car.
abstract class AuthService extends ChangeNotifier {
  /// False when the build has no Supabase keys: the app then runs without
  /// accounts, as it did before login existed.
  bool get isConfigured;

  /// Null when nobody is logged in.
  AuthUser? get user;

  Future<void> signIn({required String email, required String password});

  /// Creates the account. Returns true when a confirmation code was emailed
  /// and must be entered with [confirmSignUp] before the user is logged in.
  Future<bool> signUp({required String email, required String password});

  /// Logs the user in with the code from the sign-up email.
  Future<void> confirmSignUp({required String email, required String code});

  /// Sends the sign-up code again.
  Future<void> resendSignUpCode(String email);

  /// Emails a reset code. Says nothing about whether the email has an account.
  Future<void> sendPasswordReset(String email);

  /// Checks the reset code, sets the new password and logs the user in.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  });

  Future<void> signOut();
}

/// Used when the build has no Supabase keys. Nobody can log in, and the app
/// does not ask.
class DisabledAuthService extends AuthService {
  @override
  bool get isConfigured => false;

  @override
  AuthUser? get user => null;

  static const _off = AuthFailure('Accounts are not set up in this build.');

  @override
  Future<void> signIn({required String email, required String password}) =>
      Future.error(_off);

  @override
  Future<bool> signUp({required String email, required String password}) =>
      Future.error(_off);

  @override
  Future<void> confirmSignUp({required String email, required String code}) =>
      Future.error(_off);

  @override
  Future<void> resendSignUpCode(String email) => Future.error(_off);

  @override
  Future<void> sendPasswordReset(String email) => Future.error(_off);

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) => Future.error(_off);

  @override
  Future<void> signOut() async {}
}

/// Shared form checks, so every screen rejects the same input.
abstract final class AuthRules {
  static const minPasswordLength = 8;

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String? email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Enter your email';
    if (!_email.hasMatch(text)) return 'Enter a valid email';
    return null;
  }

  static String? password(String? value) {
    if ((value ?? '').length < minPasswordLength) {
      return 'Use at least $minPasswordLength characters';
    }
    return null;
  }

  static String? code(String? value) {
    final text = value?.trim() ?? '';
    if (!RegExp(r'^\d{6}$').hasMatch(text)) return 'Enter the 6-digit code';
    return null;
  }
}
