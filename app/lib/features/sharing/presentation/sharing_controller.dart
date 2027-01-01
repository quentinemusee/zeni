import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/data/contributions_data_providers.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'sharing_controller.g.dart';

/// Fetches the requests of the space shown after a change there: it may wait
/// for the other members. When it does not, the joint account pays for
/// something else each month. A failure stays silent: the change was sent, and
/// the next sync tells.
void refreshRequests(Ref ref) {
  final space = ref.read(currentSpaceProvider).value;
  if (space == null || space.isPersonal) return;
  unawaited(ref.read(sharingRepositoryProvider).refresh(space.id));
  unawaited(_refreshContributions(ref, space));
}

Future<void> _refreshContributions(Ref ref, Space space) async {
  final month = ref.read(currentBudgetMonthProvider);
  if (month == null) return;
  await ref.read(contributionsRepositoryProvider).refresh(space.id, month);
}

/// Changes to shared spaces; the error of the state is a [Failure].
@riverpod
class SharingController extends _$SharingController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Whether a change is under way. The second of two quick taps comes before
  /// its button turns grey: what a button sends at once checks this first.
  bool get _isBusy => state.isLoading;

  Future<Result<T, Failure>> _run<T>(
    Future<Result<T, Failure>> Function() action,
  ) async {
    state = const AsyncLoading();
    final result = await action();
    if (!ref.mounted) return result;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result;
  }

  /// Runs a change, tells [then] what it gave, and fetches everything again:
  /// it shows on every screen. A link may replace the page it comes from
  /// before the answer, and nothing of this must be lost.
  ///
  /// Without [wait], the answer comes as soon as the change is made: for one
  /// that already fetched what its page shows.
  Future<Result<T, Failure>> _change<T>(
    Future<Result<T, Failure>> Function() action, {
    void Function(T value)? then,
    bool wait = true,
  }) async {
    final sync = ref.read(appSyncProvider.notifier);
    final result = await _run(action);
    if (result case Ok(:final value)) {
      then?.call(value);
      final everything = sync.refresh();
      if (wait) {
        await everything;
      } else {
        unawaited(everything);
      }
    }
    return result;
  }

  /// Fetches the members, requests and visibilities of the current shared
  /// space, its contributions, the shared expenses and the space's balances.
  Future<void> refresh() async {
    final space = ref.read(currentSpaceProvider).value;
    if (space == null) return;
    final expenses = ref.read(sharedExpensesRepositoryProvider);
    if (!space.isPersonal) {
      final contributions = _refreshContributions(ref, space);
      await ref.read(sharingRepositoryProvider).refresh(space.id);
      await contributions;
    }
    await expenses.refresh(space.id);
  }

  /// Creates a shared space and shows it; returns whether it worked.
  Future<bool> create(String name) async => (await _change(
    () => ref.read(sharingChangesProvider).create(name),
    then: ref.read(selectedSpaceIdProvider.notifier).select,
  )).isOk;

  /// Joins the space of an invitation and shows it.
  Future<bool> join(String token) async => (await _change(
    () => ref.read(sharingChangesProvider).join(token),
    then: ref.read(selectedSpaceIdProvider.notifier).select,
  )).isOk;

  /// Makes a link that lets others join; returns its token, `null` when it
  /// failed.
  Future<String?> invite(String spaceId) async {
    if (_isBusy) return null;
    final result = await _run(
      () => ref.read(sharingRepositoryProvider).createInvitation(spaceId),
    );
    return result.valueOrNull;
  }

  /// Leaves a shared space; the personal space shows again.
  Future<bool> leave(String spaceId) async {
    final selected = ref.read(selectedSpaceIdProvider.notifier);
    final personal = ref.read(personalSpaceProvider).value;
    final left = await _change(
      () => ref.read(sharingChangesProvider).leave(spaceId),
      then: (_) {
        if (personal != null) selected.select(personal.id);
      },
    );
    return left.isOk;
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
    if (space == null || _isBusy) return false;
    final result = await _change(
      () => ref.read(sharingChangesProvider).inSpace(space.id, change),
      wait: false,
    );
    return result.isOk;
  }

  /// Chooses the main currency of [space], or lets it follow its current
  /// accounts again when null; a shared space asks its members first.
  Future<bool> setMainCurrency(Space space, Currency? currency) async {
    if (_isBusy) return false;
    final result = await _change(
      () => ref
          .read(sharingRepositoryProvider)
          .setMainCurrency(space.id, currency),
    );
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
    if (_isBusy) return null;
    final result = await _change(
      () =>
          ref.read(sharingRepositoryProvider).shareAccount(accountId, spaceId),
    );
    return result.valueOrNull;
  }

  /// Says that the common account [accountId] is the same as [intoId]: they
  /// become one once the other members agree.
  Future<bool> mergeAccount(String accountId, String intoId) async {
    final result = await _change(
      () => ref
          .read(sharingRepositoryProvider)
          .mergeCommonAccount(accountId, intoId),
    );
    return result.isOk;
  }

  /// Stops the user's bank feeding the common account [accountId].
  Future<bool> unshareAccount(String accountId) async {
    final result = await _change(
      () => ref.read(sharingRepositoryProvider).unshareAccount(accountId),
    );
    return result.isOk;
  }

  /// Moves a manual account to [spaceId], then fetches the accounts again.
  Future<bool> moveAccount(String accountId, String spaceId) async {
    if (_isBusy) return false;
    final result = await _change(
      () => ref.read(sharingRepositoryProvider).moveAccount(accountId, spaceId),
    );
    return result.isOk;
  }
}
