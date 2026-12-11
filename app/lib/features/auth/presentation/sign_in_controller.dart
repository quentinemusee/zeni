import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

part 'sign_in_controller.g.dart';

/// Drives the sign-in button; errors carry a `Failure`.
@riverpod
class SignInController extends _$SignInController {
  @override
  FutureOr<void> build() {}

  Future<void> signIn() async {
    state = const AsyncLoading();
    final result = await ref.read(signInWithGoogleProvider)();
    if (!ref.mounted) return;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
  }
}
