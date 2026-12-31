import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/mistakes.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';

/// Runs a call to Supabase and turns any exception into a [Failure].
///
/// Repositories wrap every remote call with it so that no exception crosses
/// the data layer.
Future<Result<T, Failure>> guardRemote<T>(Future<T> Function() call) async {
  try {
    return Ok(await call());
  } on Object catch (error, stack) {
    final cause = _causeOf(error, stack);
    reportMistake(cause.error, cause.stackTrace);
    return Err(failureFromError(cause.error));
  }
}

/// Maps an exception thrown by Supabase or the network stack to a [Failure].
Failure failureFromError(Object error) => switch (_causeOf(
  error,
  StackTrace.empty,
).error) {
  SocketException() ||
  TimeoutException() ||
  ClientException() => const NetworkFailure(),
  // The server gives no code to a mail that its sender refused.
  AuthRetryableFetchException(:final message)
      when message.contains('Error sending') =>
    const MailNotSentFailure(),
  AuthRetryableFetchException() ||
  FunctionsFetchException() => const NetworkFailure(),
  final AuthException error => _authFailure(error),
  // No row returned by `.single()`.
  PostgrestException(code: 'PGRST116' || 'P0002') => const NotFoundFailure(),
  // RLS or privilege violation.
  PostgrestException(code: '42501') => const UnauthorizedFailure(),
  // A value the server rejects (invalid_parameter_value).
  PostgrestException(code: '22023') => const InvalidInputFailure(),
  final cause => UnexpectedFailure(cause),
};

/// What Supabase Auth refused, from the code of its answer.
Failure _authFailure(AuthException error) => switch (error.code) {
  'invalid_credentials' => const WrongCredentialsFailure(),
  'user_already_exists' || 'email_exists' => const EmailTakenFailure(),
  'weak_password' || 'same_password' => const WeakPasswordFailure(),
  'email_not_confirmed' => const EmailNotConfirmedFailure(),
  'over_request_rate_limit' => const TooManyAttemptsFailure(),
  'over_email_send_rate_limit' ||
  'email_address_not_authorized' => const MailNotSentFailure(),
  'otp_expired' ||
  'flow_state_expired' ||
  'flow_state_not_found' ||
  'bad_code_verifier' => const LinkExpiredFailure(),
  'validation_failed' || 'email_address_invalid' => const InvalidInputFailure(),
  _ when error.statusCode == '429' => const TooManyAttemptsFailure(),
  // Nothing the user can sign in again for: an answer that cannot be read, a
  // way to sign in that the project does not have.
  _ when error is AuthUnknownException => UnexpectedFailure(error),
  'signup_disabled' || 'email_provider_disabled' => UnexpectedFailure(error),
  _ when error.statusCode?.startsWith('5') ?? false => UnexpectedFailure(error),
  _ => const UnauthorizedFailure(),
};

/// What made a call fail: [error] or, of calls awaited together, the first
/// error, as `(a, b).wait` gives them.
AsyncError _causeOf(Object error, StackTrace stack) {
  final first = error is ParallelWaitError<Object?, Object?>
      ? _firstOf(error.errors)
      : null;
  return first == null
      ? AsyncError(error, stack)
      : _causeOf(first.error, first.stackTrace);
}

AsyncError? _firstOf(Object? errors) => switch (errors) {
  (final AsyncError? a, final AsyncError? b) => a ?? b,
  (final AsyncError? a, final AsyncError? b, final AsyncError? c) =>
    a ?? b ?? c,
  (
    final AsyncError? a,
    final AsyncError? b,
    final AsyncError? c,
    final AsyncError? d,
  ) =>
    a ?? b ?? c ?? d,
  (
    final AsyncError? a,
    final AsyncError? b,
    final AsyncError? c,
    final AsyncError? d,
    final AsyncError? e,
  ) =>
    a ?? b ?? c ?? d ?? e,
  final List<AsyncError?> all => all.nonNulls.firstOrNull,
  _ => null,
};
