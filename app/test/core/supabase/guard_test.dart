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
      failureFromError(const PostgrestException(message: '', code: '42501')),
      isA<UnauthorizedFailure>(),
    );
    expect(
      failureFromError(const PostgrestException(message: '', code: '22023')),
      isA<InvalidInputFailure>(),
    );
    expect(failureFromError(StateError('x')), isA<UnexpectedFailure>());
  });
}
