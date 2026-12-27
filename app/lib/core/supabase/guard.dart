import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';

/// Runs a call to Supabase and turns any exception into a [Failure].
///
/// Repositories wrap every remote call with it so that no exception crosses
/// the data layer.
Future<Result<T, Failure>> guardRemote<T>(Future<T> Function() call) async {
  try {
    return Ok(await call());
  } on Object catch (error) {
    return Err(failureFromError(error));
  }
}

/// Maps an exception thrown by Supabase or the network stack to a [Failure].
Failure failureFromError(Object error) {
  if (error is ParallelWaitError<Object?, Object?>) {
    final first = _firstOf(error.errors);
    if (first != null) return failureFromError(first.error);
  }
  return switch (error) {
    SocketException() ||
    TimeoutException() ||
    ClientException() => const NetworkFailure(),
    AuthRetryableFetchException() ||
    FunctionsFetchException() => const NetworkFailure(),
    AuthException() => const UnauthorizedFailure(),
    // No row returned by `.single()`.
    PostgrestException(code: 'PGRST116' || 'P0002') => const NotFoundFailure(),
    // RLS or privilege violation.
    PostgrestException(code: '42501') => const UnauthorizedFailure(),
    // A value the server rejects (invalid_parameter_value).
    PostgrestException(code: '22023') => const InvalidInputFailure(),
    _ => UnexpectedFailure(error),
  };
}

/// The first error of calls awaited together, as `(a, b).wait` gives them.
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
  final List<AsyncError?> all => all.nonNulls.firstOrNull,
  _ => null,
};
