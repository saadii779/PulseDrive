import 'package:flutter_test/flutter_test.dart';
import 'package:pulsedrive/services/auth/auth_service.dart';
import 'package:pulsedrive/services/auth/supabase_auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  String message(String code, {String? status}) => SupabaseAuthService.describe(
    AuthException('server text', code: code, statusCode: status),
  ).message;

  test('Supabase error codes become plain messages', () {
    expect(message('invalid_credentials'), 'Email or password is wrong.');
    expect(message('otp_expired'), 'The code is wrong or has expired.');
    expect(message('user_already_exists'), contains('already exists'));
    expect(message('over_email_send_rate_limit'), contains('Too many'));
    expect(message('anything_else', status: '429'), contains('Too many'));
    expect(message('anything_else'), 'Something went wrong. Try again.');
  });

  test('unconfirmed email asks for the code', () {
    final failure = SupabaseAuthService.describe(
      AuthException('x', code: 'email_not_confirmed'),
    );
    expect(failure.needsConfirmation, isTrue);
  });

  test('form rules', () {
    expect(AuthRules.email('a@b.co'), isNull);
    expect(AuthRules.email('a@b'), isNotNull);
    expect(AuthRules.password('1234567'), isNotNull);
    expect(AuthRules.password('12345678'), isNull);
    expect(AuthRules.code('12345'), isNotNull);
    expect(AuthRules.code('123456'), isNull);
  });
}
