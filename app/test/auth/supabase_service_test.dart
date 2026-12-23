import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';
import 'package:pulsedrive/services/auth/supabase_auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _email = 'saad@example.com';
const _user = {
  'id': 'user-1',
  'email': _email,
  'aud': 'authenticated',
  'created_at': '2026-12-18T00:00:00Z',
  'app_metadata': <String, dynamic>{},
  'user_metadata': <String, dynamic>{},
};

/// An unsigned token with the expiry the client reads.
String _token(DateTime expiry) {
  String part(Object o) =>
      base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  final exp = expiry.millisecondsSinceEpoch ~/ 1000;
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'sub': 'user-1', 'exp': exp})}.c2ln';
}

Map<String, dynamic> _session({bool expired = false}) => {
  'access_token': _token(DateTime.now().add(Duration(hours: expired ? -1 : 1))),
  'token_type': 'bearer',
  'expires_in': 3600,
  'refresh_token': 'refresh',
  'user': _user,
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {
    'content-type': 'application/json',
    'x-supabase-api-version': '2024-01-01',
  },
);

class _Storage extends GotrueAsyncStorage {
  final _items = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => _items[key];
  @override
  Future<void> removeItem({required String key}) async => _items.remove(key);
  @override
  Future<void> setItem({required String key, required String value}) async =>
      _items[key] = value;
}

GoTrueClient _client(
  Future<http.Response> Function(http.Request) handler, {
  bool autoRefresh = false,
}) => GoTrueClient(
  url: 'http://auth.test',
  autoRefreshToken: autoRefresh,
  httpClient: MockClient(handler),
  asyncStorage: _Storage(),
);

void main() {
  test('sign up needs a code while the server gives no session', () async {
    final service = SupabaseAuthService(
      _client(
        (_) async => _json({
          ..._user,
          'identities': [
            {
              'id': 'i',
              'identity_id': 'i',
              'user_id': 'user-1',
              'identity_data': <String, dynamic>{},
              'provider': 'email',
              'created_at': '2026-12-18T00:00:00Z',
              'last_sign_in_at': '2026-12-18T00:00:00Z',
            },
          ],
        }),
      ),
    );
    expect(await service.signUp(email: _email, password: 'longpass1'), isTrue);
    expect(service.user, isNull);
  });

  test('sign up logs in when the server gives a session', () async {
    final service = SupabaseAuthService(
      _client((_) async => _json(_session())),
    );
    expect(await service.signUp(email: _email, password: 'longpass1'), isFalse);
    expect(service.user?.email, _email);
  });

  test('sign up with a taken email says so', () async {
    final service = SupabaseAuthService(
      _client((_) async => _json({..._user, 'identities': <Object>[]})),
    );
    await expectLater(
      service.signUp(email: _email, password: 'longpass1'),
      throwsA(
        isA<AuthFailure>().having(
          (f) => f.message,
          'message',
          contains('already exists'),
        ),
      ),
    );
  });

  test('a lost connection is reported as no internet', () async {
    final service = SupabaseAuthService(
      _client((_) async => throw http.ClientException('no route')),
    );
    await expectLater(
      service.signIn(email: _email, password: 'longpass1'),
      throwsA(
        isA<AuthFailure>().having(
          (f) => f.message,
          'message',
          contains('No internet'),
        ),
      ),
    );
  });

  test('a server fault is not blamed on the internet', () async {
    final service = SupabaseAuthService(
      _client((_) async => _json({'message': 'mail failed'}, 500)),
    );
    await expectLater(
      service.sendPasswordReset(_email),
      throwsA(
        isA<AuthFailure>().having(
          (f) => f.message,
          'message',
          contains('server has a problem'),
        ),
      ),
    );
  });

  test('a refused new password can be corrected with the same code', () async {
    var codeChecks = 0;
    var passwordTries = 0;
    final service = SupabaseAuthService(
      _client((request) async {
        if (request.url.path == '/verify') {
          // Like the real server: a code works once.
          return ++codeChecks == 1
              ? _json(_session())
              : _json({'code': 'otp_expired', 'message': 'x'}, 403);
        }
        return ++passwordTries == 1
            ? _json({'code': 'same_password', 'message': 'x'}, 422)
            : _json(_user);
      }),
    );
    Future<void> reset(String password) => service.resetPassword(
      email: _email,
      code: '123456',
      newPassword: password,
    );
    await expectLater(
      reset('oldpass12'),
      throwsA(
        isA<AuthFailure>().having(
          (f) => f.message,
          'message',
          contains('must be different'),
        ),
      ),
    );
    await reset('newpass12');
    expect(codeChecks, 1);
    expect(service.user?.email, _email);
  });

  test('an expired session stays logged in while offline', () async {
    final client = _client(
      (_) async => throw http.ClientException('offline'),
      autoRefresh: true, // As in the app.
    );
    addTearDown(client.dispose);
    final service = SupabaseAuthService(client);
    final saved = jsonEncode(_session(expired: true));
    // The two calls supabase_flutter makes when the app starts.
    await client.setInitialSession(saved);
    await expectLater(client.recoverSession(saved), throwsA(anything));
    expect(service.user?.email, _email);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('log out works offline', () async {
    final client = _client((_) async => throw http.ClientException('offline'));
    final service = SupabaseAuthService(client);
    await client.setInitialSession(jsonEncode(_session()));
    try {
      await service.signOut();
    } on AuthFailure {
      // Checked below: the phone must be logged out either way.
    }
    expect(service.user, isNull);
  });
}
