import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

part 'email_auth_controller.g.dart';

/// Runs what an account with a password asks of the server. Each action
/// tells whether it worked; the state carries the [Failure] of the last one.
///
/// Passwords only go through: nothing here keeps or writes them.
@riverpod
class EmailAuthController extends _$EmailAuthController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Forgets the failure of the last action: the form has changed since.
  void forgetFailure() {
    if (state.hasError) state = const AsyncData(null);
  }

  Future<bool> signIn({required String email, required String password}) =>
      _run(
        () =>
            ref.read(signInWithEmailProvider)(email: email, password: password),
      );

  Future<bool> createAccount({required String email, required String name}) =>
      _run(() => ref.read(createAccountProvider)(email: email, name: name));

  Future<bool> askReset(String email) =>
      _run(() => ref.read(askPasswordResetProvider)(email));

  /// Opens the session of the link of a mail.
  Future<bool> openLink(String? code) =>
      _run(() => ref.read(openAuthLinkProvider)(code));

  /// Opens the session of the code of a mail.
  Future<bool> openCode({
    required String email,
    required String code,
    required AuthLink link,
  }) => _run(
    () => ref.read(openMailCodeProvider)(email: email, code: code, link: link),
  );

  Future<bool> choosePassword(String password) =>
      _run(() => ref.read(choosePasswordProvider)(password));

  Future<bool> changePassword({
    required String current,
    required String next,
  }) => _run(
    () => ref.read(changePasswordProvider)(current: current, next: next),
  );

  Future<bool> _run(Future<Result<void, Failure>> Function() action) async {
    // The second of two quick taps would ask twice.
    if (state.isLoading) return false;
    state = const AsyncLoading();
    final result = await action();
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }
}
