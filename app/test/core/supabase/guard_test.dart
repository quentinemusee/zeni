import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/supabase/guard.dart';

void main() {
  test('guardRemote wraps values and errors', () async {
    expect((await guardRemote(() async => 1)).valueOrNull, 1);
    expect(
      (await guardRemote<int>(() => throw const SocketException('offline')))
          .failureOrNull,
      isA<NetworkFailure>(),
    );
  });

  test('failureFromError maps known errors', () {
    expect(failureFromError(const SocketException('x')), isA<NetworkFailure>());
    expect(failureFromError(TimeoutException('x')), isA<NetworkFailure>());
    expect(failureFromError(ClientException('x')), isA<NetworkFailure>());
    expect(
      failureFromError(AuthRetryableFetchException()),
      isA<NetworkFailure>(),
    );
    expect(
      failureFromError(const AuthException('expired')),
      isA<UnauthorizedFailure>(),
    );
    expect(
      failureFromError(const PostgrestException(message: '', code: 'PGRST116')),
      isA<NotFoundFailure>(),
    );
    expect(
      failureFromError(const PostgrestException(message: '', code: 'P0002')),
      isA<NotFoundFailure>(),
    );
    expect(
      failureFromError(const PostgrestException(message: '', code: '42501')),
      isA<UnauthorizedFailure>(),
    );
    expect(
      failureFromError(const PostgrestException(message: '', code: '22023')),
      isA<InvalidInputFailure>(),
    );
    expect(failureFromError(StateError('x')), isA<UnexpectedFailure>());
  });

  test('failureFromError tells what Supabase Auth refused', () {
    Failure of(String code, {String status = '400'}) =>
        failureFromError(AuthApiException('', statusCode: status, code: code));

    expect(of('invalid_credentials'), isA<WrongCredentialsFailure>());
    expect(of('user_already_exists'), isA<EmailTakenFailure>());
    expect(of('weak_password'), isA<WeakPasswordFailure>());
    expect(of('same_password'), isA<WeakPasswordFailure>());
    expect(
      failureFromError(
        AuthWeakPasswordException(message: '', statusCode: '422', reasons: []),
      ),
      isA<WeakPasswordFailure>(),
    );
    expect(of('email_not_confirmed'), isA<EmailNotConfirmedFailure>());
    expect(of('over_request_rate_limit'), isA<TooManyAttemptsFailure>());
    expect(of('over_email_send_rate_limit'), isA<MailNotSentFailure>());
    expect(of('email_address_not_authorized'), isA<MailNotSentFailure>());
    expect(
      failureFromError(
        AuthRetryableFetchException(
          message: '{"message":"Error sending recovery email"}',
          statusCode: '500',
        ),
      ),
      isA<MailNotSentFailure>(),
    );
    expect(
      failureFromError(
        AuthUnknownException(message: 'Empty', originalError: 'x'),
      ),
      isA<UnexpectedFailure>(),
    );
    expect(of('other', status: '429'), isA<TooManyAttemptsFailure>());
    expect(of('flow_state_not_found'), isA<LinkExpiredFailure>());
    expect(of('email_address_invalid'), isA<InvalidInputFailure>());
    expect(of('signup_disabled'), isA<UnexpectedFailure>());
    expect(of('unexpected_failure', status: '500'), isA<UnexpectedFailure>());
    expect(of('session_not_found', status: '403'), isA<UnauthorizedFailure>());
  });

  test('guardRemote tells why calls made together failed', () async {
    Future<int> ok() async => 1;
    Future<int> offline() async => throw const SocketException('offline');
    Future<int> refused() async =>
        throw const PostgrestException(message: '', code: '42501');

    Future<Failure?> failureOf(Future<Object?> Function() call) async =>
        (await guardRemote(call)).failureOrNull;

    expect(await failureOf(() => (ok(), ok()).wait), isNull);
    expect(
      await failureOf(() => (ok(), offline()).wait),
      isA<NetworkFailure>(),
    );
    // The first one tells enough.
    expect(
      await failureOf(() => (ok(), refused(), offline()).wait),
      isA<UnauthorizedFailure>(),
    );
    expect(
      await failureOf(() => (ok(), ok(), ok(), offline()).wait),
      isA<NetworkFailure>(),
    );
    expect(
      await failureOf(() => (ok(), ok(), ok(), ok(), offline()).wait),
      isA<NetworkFailure>(),
    );
    expect(
      await failureOf(() => [ok(), offline()].wait),
      isA<NetworkFailure>(),
    );
    // Not calls of this app: never silent.
    expect(
      failureFromError(ParallelWaitError(null, 'x')),
      isA<UnexpectedFailure>(),
    );
  });
}
