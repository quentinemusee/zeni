import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/notifications/presentation/phone_alerts.dart';

part 'settings_controller.g.dart';

/// Runs the settings actions, which tell whether they worked; errors carry a
/// [Failure].
@riverpod
class SettingsController extends _$SettingsController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Speaks [language] from now on.
  Future<bool> changeLanguage(AppLanguage language) =>
      _run(() => ref.read(changeLanguageProvider)(language));

  /// Calls the user [name] from now on.
  Future<bool> changeName(String name) =>
      _changeMember(() => ref.read(changeNameProvider)(name));

  /// Saves what the user earns a month, `null` when they do not say it, and
  /// whether the members of their spaces see it.
  Future<bool> changeIncome(Money? income, {required bool isShown}) =>
      _changeMember(
        () => ref.read(changeIncomeProvider)(income, isShown: isShown),
      );

  /// Changes what the members of a space also come with.
  Future<bool> _changeMember(
    Future<Result<void, Failure>> Function() change,
  ) async {
    final sync = ref.read(appSyncProvider.notifier);
    final done = await _run(change);
    if (done) unawaited(sync.refresh());
    return done;
  }

  /// Closes the session.
  Future<bool> signOut() {
    final auth = ref.read(authRepositoryProvider);
    final alerts = ref.read(phoneAlertsProvider.notifier);
    return _run(() => alerts.forget().then((_) => auth.signOut()));
  }

  /// Deletes the account for good, then closes the session.
  Future<bool> deleteAccount() =>
      _run(ref.read(authRepositoryProvider).deleteAccount);

  Future<bool> _run(Future<Result<void, Failure>> Function() action) async {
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
