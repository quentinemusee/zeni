import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

part 'settings_controller.g.dart';

/// Runs the settings actions; errors carry a `Failure`.
@riverpod
class SettingsController extends _$SettingsController {
  @override
  FutureOr<void> build() {}

  Future<void> changeLanguage(AppLanguage language) =>
      _run(() => ref.read(changeLanguageProvider)(language));

  Future<void> signOut() => _run(ref.read(authRepositoryProvider).signOut);

  Future<void> _run(Future<Result<void, Failure>> Function() action) async {
    state = const AsyncLoading();
    final result = await action();
    if (!ref.mounted) return;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
  }
}
