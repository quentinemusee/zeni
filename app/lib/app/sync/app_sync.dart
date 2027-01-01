import 'dart:async';

import 'package:meta/meta.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/bank_syncs_running.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/files/data/files_data_providers.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

part 'app_sync.g.dart';

/// Where the exchanges with the server stand.
@immutable
final class SyncStatus {
  /// Creates a status.
  const new({
    this.running = false,
    this.lastSuccess,
    this.failure,
    this.bankFailure,
  });

  /// Whether one is running.
  final bool running;

  /// When the last one that worked started; `null` when none did since the
  /// app opened.
  final DateTime? lastSuccess;

  /// Why the screens may be out of date: the last one failed, and none has
  /// worked since.
  final Failure? failure;

  /// Why the banks, the last time the user asked them, told nothing.
  final Failure? bankFailure;
}

/// Keeps the cache, the only thing the screens read, in step with the
/// server.
@Riverpod(keepAlive: true)
class AppSync extends _$AppSync {
  /// How long what was fetched stays good.
  static const _freshness = Duration(minutes: 5);

  Future<void>? _current;
  Future<void>? _next;

  @override
  SyncStatus build() {
    // Nothing is known yet about the data of the next user.
    ref.watch(authUserIdProvider);
    return const SyncStatus();
  }

  /// Fetches everything the screens show. While a run is going on, the calls
  /// share one more run after it, which is sure to see what just changed.
  Future<void> refresh() {
    final current = _current;
    if (current == null) {
      return _current = _run().whenComplete(() => _current = null);
    }
    return _next ??= _after(current);
  }

  /// Fetches everything again after a while without it, unless the last run is
  /// recent.
  Future<void> catchUp() async {
    // The day may have changed.
    ref.invalidate(clockProvider);
    final SyncStatus(:failure, :lastSuccess) = state;
    if (failure != null ||
        lastSuccess == null ||
        ref.read(clockProvider).difference(lastSuccess) >= _freshness) {
      await refresh();
    }
  }

  /// Waits for the run that is going on, or for a new one.
  Future<void> join() => _current ?? refresh();

  Future<void> _after(Future<void> current) async {
    try {
      await current;
    } finally {
      _next = null;
    }
    await refresh();
  }

  /// Asks the banks for what is new, then fetches everything again.
  Future<void> syncBanks() =>
      ref.read(bankSyncsRunningProvider.notifier).track(() async {
        final synced = await ref.read(syncBanksProvider)();
        await refresh();
        if (!ref.mounted) return;
        // Without a network, both fail: once is enough to tell it.
        if (synced case Err(:final failure) when state.failure == null) {
          state = SyncStatus(
            lastSuccess: state.lastSuccess,
            bankFailure: failure,
          );
        }
      });

  Future<void> _run() async {
    // An app left open would live in the past.
    ref.invalidate(clockProvider);
    final startedAt = ref.read(clockProvider);
    _tellRunning(state.failure);
    // It may take long to fail without a network, and the phone may be wrong
    // about it: tell at once, and try all the same.
    final connected = await ref.read(networkProvider).isConnected();
    if (!ref.mounted) return;
    if (!connected) _tellRunning(const NetworkFailure());
    // What the phone kept goes first, so that the fetch brings what the
    // server made of it.
    final late = ref.read(lateChangesProvider.notifier);
    final sent = await late.send();
    if (!ref.mounted) return;
    final (fetched, _) = await (_fetch(startedAt), late.learnKinds()).wait;
    if (!ref.mounted) return;
    if (fetched == null) {
      await ref.read(lastSyncStoreProvider).write(startedAt);
      // The cache now shows them: nothing has to stand above it any more.
      await late.settle(sent.ids);
    }
    if (!ref.mounted) return;
    state = SyncStatus(
      lastSuccess: fetched == null ? startedAt : state.lastSuccess,
      // A change that could not leave is no connection, whatever came after:
      // the user sees that it waits, and can try again.
      failure: fetched ?? (sent.isCut ? const NetworkFailure() : null),
    );
  }

  void _tellRunning(Failure? failure) => state = SyncStatus(
    running: true,
    lastSuccess: state.lastSuccess,
    failure: failure,
  );

  Future<Failure?> _fetch(DateTime startedAt) async {
    // The profile and the spaces first: the rest depends on them.
    final user = await ref.read(syncUserDataProvider)();
    if (user case Err(:final failure)) return failure;
    if (!ref.mounted) return null;
    final spaces = await ref.read(spacesRepositoryProvider).watchSpaces().first;
    if (!ref.mounted) return null;
    final sharing = ref.read(sharingRepositoryProvider);
    final expenses = ref.read(sharedExpensesRepositoryProvider);
    final shared = [
      for (final space in spaces)
        if (!space.isPersonal) space.id,
    ];
    final totals = ref.read(totalsRefresherProvider.notifier);
    final (failure, results) = await (
      totals.now(),
      Future.wait([
        _fetchAccounts(startedAt),
        ref.read(transactionsRepositoryProvider).refresh(),
        ref.read(notificationsRepositoryProvider).refresh(),
        ref.read(importsRepositoryProvider).refresh(),
        for (final id in shared) sharing.refresh(id),
        // Without any group left, it still forgets the expenses of the last
        // one.
        for (final id in shared.isEmpty ? spaces.map((s) => s.id) : shared)
          expenses.refresh(id),
      ]),
    ).wait;
    final first =
        results.map((result) => result.failureOrNull).nonNulls.firstOrNull ??
        failure;
    // What is on the screen goes before the rest. The rest does not wait for
    // what the server refuses; without a network, it would not come either.
    if (first is NetworkFailure || !ref.mounted) return first;
    final others = await totals.others();
    return first ?? others;
  }

  Future<Result<void, Failure>> _fetchAccounts(DateTime startedAt) async {
    final accounts = await ref.read(accountsRepositoryProvider).refresh();
    if (accounts.isOk && ref.mounted) {
      await ref.read(lastSyncStoreProvider).write(startedAt, .accounts);
    }
    return accounts;
  }
}

/// Whether the server cannot be reached, from a sync that tells it until the
/// next one that works. The app then shows what it knows, and only keeps the
/// changes the server takes late.
@riverpod
bool offline(Ref ref) => ref.watch(appSyncProvider).failure is NetworkFailure;
