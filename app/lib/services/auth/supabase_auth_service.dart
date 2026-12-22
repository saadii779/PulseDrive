import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import 'auth_service.dart';

/// [AuthService] on Supabase Auth. Supabase keeps the session on the phone
/// and refreshes it when the internet is back.
class SupabaseAuthService extends AuthService {
  SupabaseAuthService(this._auth) {
    _changes = _auth.onAuthStateChange.listen(
      (_) => notifyListeners(),
      // A failed background token refresh must not crash the app; the user
      // stays logged in on the phone until the server says otherwise.
      onError: (Object _) {},
    );
  }

  final sb.GoTrueClient _auth;
  late final StreamSubscription<sb.AuthState> _changes;
  String? _usedResetCode;

  @override
  bool get isConfigured => true;

  @override
  AuthUser? get user {
    final u = _auth.currentUser;
    if (u == null) return null;
    return AuthUser(id: u.id, email: u.email ?? '');
  }

  @override
  Future<void> signIn({required String email, required String password}) =>
      _guard(
        () => _auth.signInWithPassword(email: email.trim(), password: password),
      );

  @override
  Future<bool> signUp({required String email, required String password}) =>
      _guard(() async {
        final response = await _auth.signUp(
          email: email.trim(),
          password: password,
        );
        // With email confirmation on, Supabase returns no session. It also
        // returns no identities when the email is already registered, so it
        // does not reveal who has an account.
        if (response.user?.identities?.isEmpty ?? false) {
          throw const AuthFailure(
            'An account with this email already exists. Log in instead.',
          );
        }
        return response.session == null;
      });

  @override
  Future<void> confirmSignUp({required String email, required String code}) =>
      _guard(
        () => _auth.verifyOTP(
          type: sb.OtpType.signup,
          email: email.trim(),
          token: code.trim(),
        ),
      );

  @override
  Future<void> resendSignUpCode(String email) =>
      _guard(() => _auth.resend(type: sb.OtpType.signup, email: email.trim()));

  @override
  Future<void> sendPasswordReset(String email) =>
      _guard(() => _auth.resetPasswordForEmail(email.trim()));

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) => _guard(() async {
    // A code works once. If the server then refuses the password (too weak, or
    // the same as before), the next try must not send the used code again.
    final proof = '${email.trim()} ${code.trim()}';
    if (_usedResetCode != proof || _auth.currentSession == null) {
      await _auth.verifyOTP(
        type: sb.OtpType.recovery,
        email: email.trim(),
        token: code.trim(),
      );
      _usedResetCode = proof;
    }
    await _auth.updateUser(sb.UserAttributes(password: newPassword));
    _usedResetCode = null;
  });

  @override
  Future<void> signOut() => _guard(
    // Local scope: logging out works offline and only ends this phone's session.
    () => _auth.signOut(scope: sb.SignOutScope.local),
  );

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AuthFailure {
      rethrow;
    } on sb.AuthRetryableFetchException catch (e) {
      // A status code means the server answered, so the internet works.
      throw e.statusCode == null
          ? const AuthFailure(
              'No internet. Check the connection and try again.',
            )
          : const AuthFailure(
              'The account server has a problem. Try again later.',
            );
    } on sb.AuthException catch (e) {
      throw describe(e);
    } on TimeoutException {
      throw const AuthFailure(
        'No internet. Check the connection and try again.',
      );
    }
  }

  /// Turns a Supabase error into a message for the user.
  static AuthFailure describe(sb.AuthException e) {
    switch (e.code) {
      case 'invalid_credentials':
        return const AuthFailure('Email or password is wrong.');
      case 'email_not_confirmed':
        return const AuthFailure(
          'Confirm your email first. Enter the code we sent you.',
          needsConfirmation: true,
        );
      case 'user_already_exists':
      case 'email_exists':
        return const AuthFailure(
          'An account with this email already exists. Log in instead.',
        );
      case 'weak_password':
        return const AuthFailure('Choose a stronger password.');
      case 'same_password':
        return const AuthFailure('The new password must be different.');
      case 'otp_expired':
        return const AuthFailure('The code is wrong or has expired.');
      case 'email_address_not_authorized':
        // Supabase's own mail service only writes to the project's team.
        return const AuthFailure('We cannot send email to this address yet.');
      case 'over_email_send_rate_limit':
      case 'over_request_rate_limit':
        return const AuthFailure(
          'Too many attempts. Wait a few minutes and try again.',
        );
    }
    if (e.statusCode == '429') {
      return const AuthFailure(
        'Too many attempts. Wait a few minutes and try again.',
      );
    }
    return const AuthFailure('Something went wrong. Try again.');
  }

  @override
  void dispose() {
    _changes.cancel();
    super.dispose();
  }
}
