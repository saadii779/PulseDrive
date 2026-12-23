import 'package:pulsedrive/services/auth/auth_service.dart';

/// An in-memory account server. Codes are always [code].
class FakeAuthService extends AuthService {
  FakeAuthService({AuthUser? signedIn}) : _user = signedIn;

  static const code = '123456';

  AuthUser? _user;
  final passwords = <String, String>{};
  final unconfirmed = <String>{};
  final sentCodes = <String>[];
  bool offline = false;

  /// Like the "Confirm email" switch in Supabase.
  bool confirmsEmail = true;

  @override
  bool get isConfigured => true;

  @override
  AuthUser? get user => _user;

  void _online() {
    if (offline) {
      throw const AuthFailure(
        'No internet. Check the connection and try again.',
      );
    }
  }

  void _logIn(String email) {
    _user = AuthUser(id: 'id-$email', email: email);
    notifyListeners();
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    _online();
    if (passwords[email] != password) {
      throw const AuthFailure('Email or password is wrong.');
    }
    if (unconfirmed.contains(email)) {
      throw const AuthFailure(
        'Confirm your email first. Enter the code we sent you.',
        needsConfirmation: true,
      );
    }
    _logIn(email);
  }

  @override
  Future<bool> signUp({required String email, required String password}) async {
    _online();
    if (passwords.containsKey(email)) {
      throw const AuthFailure(
        'An account with this email already exists. Log in instead.',
      );
    }
    passwords[email] = password;
    if (!confirmsEmail) {
      _logIn(email);
      return false;
    }
    unconfirmed.add(email);
    sentCodes.add(email);
    return true;
  }

  @override
  Future<void> confirmSignUp({
    required String email,
    required String code,
  }) async {
    _online();
    if (code != FakeAuthService.code) {
      throw const AuthFailure('The code is wrong or has expired.');
    }
    unconfirmed.remove(email);
    _logIn(email);
  }

  @override
  Future<void> resendSignUpCode(String email) async {
    _online();
    sentCodes.add(email);
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    _online();
    sentCodes.add(email);
  }

  @override
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    _online();
    if (code != FakeAuthService.code || !passwords.containsKey(email)) {
      throw const AuthFailure('The code is wrong or has expired.');
    }
    passwords[email] = newPassword;
    _logIn(email);
  }

  @override
  Future<void> signOut() async {
    _user = null;
    notifyListeners();
  }
}
