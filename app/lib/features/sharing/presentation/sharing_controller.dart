import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

part 'sharing_controller.g.dart';

/// Changes to shared spaces; the error of the state is a [Failure].
@riverpod
class SharingController extends _$SharingController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<Result<T, Failure>> _run<T>(
    Future<Result<T, Failure>> Function() action,
  ) async {
    state = const AsyncLoading();
    final result = await action();
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result;
  }

  /// Fetches the members, requests and visibilities of the current shared
  /// space, the shared expenses and the space's balances.
  Future<void> refresh() async {
    final space = ref.read(currentSpaceProvider).value;
    if (space == null) return;
    if (!space.isPersonal) {
      await ref.read(sharingRepositoryProvider).refresh(space.id);
    }
    await ref.read(sharedExpensesRepositoryProvider).refresh(space.id);
  }

  /// Creates a shared space and shows it; returns whether it worked.
  Future<bool> create(String name) async {
    final created = await _run(
      () => ref.read(sharingChangesProvider).create(name),
    );
    if (created case Ok(:final value)) {
      ref.read(selectedSpaceIdProvider.notifier).select(value);
      await refreshAll();
      return true;
    }
    return false;
  }

  /// Joins the space of an invitation and shows it.
  Future<bool> join(String token) async {
    final joined = await _run(
      () => ref.read(sharingChangesProvider).join(token),
    );
    if (joined case Ok(:final value)) {
      ref.read(selectedSpaceIdProvider.notifier).select(value);
      await refreshAll();
      return true;
    }
    return false;
  }

  /// Leaves a shared space; the personal space shows again.
  Future<bool> leave(String spaceId) async {
    final left = await _run(
      () => ref.read(sharingChangesProvider).leave(spaceId),
    );
    if (left case Ok()) {
      final personal = ref.read(personalSpaceProvider).value;
      if (personal != null) {
        ref.read(selectedSpaceIdProvider.notifier).select(personal.id);
      }
      await ref.read(accountsRepositoryProvider).refresh();
      return true;
    }
    return false;
  }

  /// Renames a shared space.
  Future<bool> rename(String spaceId, String name) async =>
      (await _run(() => ref.read(sharingChangesProvider).rename(spaceId, name)))
          .isOk;

  /// Runs [change] on the current space, then refreshes it.
  Future<bool> change(
    Future<Result<void, Failure>> Function(SharingRepository sharing) change,
  ) async {
    final space = ref.read(currentSpaceProvider).value;
    if (space == null) return false;
    final result = await _run(
      () => ref.read(sharingChangesProvider).inSpace(space.id, change),
    );
    if (result.isOk) await refreshAll();
    return result.isOk;
  }

  /// Shows a personal account in [space] at [level] (null hides it).
  Future<bool> setVisibility(
    String accountId,
    Space space,
    AccountVisibility? level,
  ) async {
    final result = await _run(
      () => ref
          .read(sharingChangesProvider)
          .inSpace(
            space.id,
            (sharing) => sharing.setVisibility(
              accountId: accountId,
              spaceId: space.id,
              level: level,
            ),
          ),
    );
    return result.isOk;
  }

  /// Marks a personal bank account as common in [spaceId]; returns the id of
  /// the common account, null when it failed.
  Future<String?> shareAccount(String accountId, String spaceId) async {
    final result = await _run(
      () =>
          ref.read(sharingRepositoryProvider).shareAccount(accountId, spaceId),
    );
    if (result case Ok(:final value)) {
      await refreshAll();
      return value;
    }
    return null;
  }

  /// Says that the common account [accountId] is the same as [intoId].
  Future<bool> mergeAccount(String accountId, String intoId) async {
    final result = await _run(
      () => ref
          .read(sharingRepositoryProvider)
          .mergeCommonAccount(accountId, intoId),
    );
    if (result.isOk) await refreshAll();
    return result.isOk;
  }

  /// Stops the user's bank feeding the common account [accountId].
  Future<bool> unshareAccount(String accountId) async {
    final result = await _run(
      () => ref.read(sharingRepositoryProvider).unshareAccount(accountId),
    );
    if (result.isOk) await refreshAll();
    return result.isOk;
  }

  /// Moves a manual account to [spaceId], then fetches the accounts again.
  Future<bool> moveAccount(String accountId, String spaceId) async {
    final result = await _run(
      () => ref.read(sharingRepositoryProvider).moveAccount(accountId, spaceId),
    );
    if (result.isOk) await refreshAll();
    return result.isOk;
  }

  Future<void> refreshAll() async {
    await ref.read(spacesRepositoryProvider).refresh();
    await refresh();
    await ref.read(accountsRepositoryProvider).refresh();
    await ref.read(transactionsRepositoryProvider).refresh();
    await ref.read(budgetsControllerProvider.notifier).refresh();
    await ref.read(provisionsControllerProvider.notifier).refresh();
  }

  /// Follows the other members' changes while signed in: each change
  /// fetches the current space again.
  void listen() {
    if (_listening != null) return;
    _listening = ref
        .read(sharingRealtimeProvider)
        .changes()
        .listen((_) => _scheduleRefresh());
    ref.onDispose(() => unawaited(_listening?.cancel()));
  }

  StreamSubscription<void>? _listening;
  Timer? _debounce;

  void _scheduleRefresh() {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(seconds: 1),
      () => unawaited(refreshAll()),
    );
  }
}
