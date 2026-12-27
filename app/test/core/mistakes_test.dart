import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/mistakes.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/supabase/guard.dart';

/// What is caught is still told, when it comes from a mistake in the code.
void main() {
  final told = <Object>[];
  late FlutterExceptionHandler? handler;
  setUp(() {
    told.clear();
    handler = FlutterError.onError;
    FlutterError.onError = (details) => told.add(details.exception);
  });
  tearDown(() => FlutterError.onError = handler);

  final mistake = TypeError();
  const trouble = FormatException('Not what the server should say');

  test('by a call to the server', () async {
    final result = await guardRemote<void>(() => throw mistake);
    expect(result.failureOrNull, isA<UnexpectedFailure>());
    await guardRemote<void>(() => throw trouble);
    expect(told, [mistake]);
  });

  test('by calls to the server awaited together', () async {
    Future<Failure?> failureOf(Object error) async {
      final result = await guardRemote(
        () => (Future<void>.error(error), Future<void>.value()).wait,
      );
      return result.failureOrNull;
    }

    expect(await failureOf(trouble), isA<UnexpectedFailure>());
    expect(told, isEmpty);
    expect(await failureOf(mistake), isA<UnexpectedFailure>());
    expect(told, [mistake]);
  });

  test('by a provider', () async {
    final container = ProviderContainer.test(
      observers: const [MistakeObserver()],
      retry: (_, _) => null,
    );
    for (final error in [mistake, trouble, const NetworkFailure()]) {
      final provider = FutureProvider((ref) => Future<void>.error(error));
      await expectLater(container.read(provider.future), throwsA(error));
    }
    expect(told, [mistake]);
  });
}
