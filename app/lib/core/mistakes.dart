import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Reports [error] when it is a mistake in the code, which those who catch it
/// would hide. Dart calls it an [Error]: an exception only tells of trouble on
/// the way.
void reportMistake(Object error, StackTrace stack) {
  if (error is! Error) return;
  FlutterError.reportError(
    FlutterErrorDetails(exception: error, stack: stack, library: 'zeni'),
  );
}

/// Reports the mistakes of the providers: Riverpod keeps them for the screens,
/// which only say that something went wrong.
final class MistakeObserver extends ProviderObserver {
  /// Creates the observer.
  const new();

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) => reportMistake(error, stackTrace);
}
