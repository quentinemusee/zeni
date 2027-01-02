import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/mistakes.dart';
import 'package:zeni/core/platform/ids.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/send_waiting_changes.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

part 'late_changes.g.dart';

/// What became of the changes sent: those the server has taken, and whether
/// the network left before the end.
typedef SentChanges = ({List<String> ids, bool isCut});

/// Keeps on the phone the changes made without a connection, and sends them
/// when the server can be reached again (`### Hors-ligne` of the
/// specification).
///
/// A change of a kind the server takes late never waits for an answer: it is
/// kept, shown above the cache at once, and sent behind. Online it leaves
/// right away, and the user only hears of it when the server does not take
/// it; offline it waits for the network. The other kinds are asked as ever,
/// and what the server refuses is told at once.
@Riverpod(keepAlive: true)
class LateChanges extends _$LateChanges {
  Future<SentChanges>? _sending;

  /// The changes the user asked to make again, by id.
  final _again = <String, Future<Result<Made, Failure>>>{};

  @override
  void build() {
    final userId = ref.watch(authUserIdProvider);
    final changes = ref.watch(waitingChangesRepositoryProvider);
    final file = ref.watch(waitingFileProvider);
    if (userId != null) unawaited(_tellLost(file, changes, userId));
  }

  WaitingChangesRepository get _changes =>
      ref.read(waitingChangesRepositoryProvider);

  /// A file that nothing opens any more held changes: the user has to know
  /// that they are not saved.
  Future<void> _tellLost(
    WaitingFile file,
    WaitingChangesRepository changes,
    String userId,
  ) => _quietly(() async {
    if (!await file.takeLost()) return;
    await changes.add(
      WaitingChange(
        id: ref.read(idsProvider).next(),
        userId: userId,
        madeAt: ref.read(clockProvider),
        change: const LostChanges(),
        state: .returned,
        word: .lost,
      ),
    );
  });

  /// Runs [action] on the file of the changes: it may close under it when
  /// the user leaves.
  Future<T?> _quietly<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on Object catch (error, stack) {
      reportMistake(error, stack);
      return null;
    }
  }

  /// Makes [change]. A kind the server takes late is kept and sent behind,
  /// without waiting for the answer; for another one, [attempt] asks the
  /// server as ever. Tells whether the server has it or the phone keeps it;
  /// fails as [attempt] does.
  Future<Result<Made, Failure>> make(
    Change change, {
    required Future<Result<void, Failure>> Function() attempt,
  }) async {
    final userId = ref.read(authUserIdProvider);
    // Nobody to keep it for: it is asked as ever.
    if (userId == null) return (await attempt()).map((_) => const Made.saved());
    final sync = ref.read(appSyncProvider.notifier);
    final offline = ref.read(appSyncProvider).failure is NetworkFailure;
    final waiting = WaitingChange(
      id: ref.read(idsProvider).next(),
      userId: userId,
      madeAt: ref.read(clockProvider),
      change: change,
    );
    final Result<Made, Failure> made;
    try {
      final keeps = (await _changes.kinds()).contains(change.kind);
      if (!offline && keeps) {
        final kept = await MakeChange(_changes).keep(waiting);
        // The sync sends it first, then brings what the server made of it.
        if (ref.mounted) unawaited(sync.refresh());
        return Ok(switch (kept.keptId) {
          final id? => Made.leaving(id),
          null => kept,
        });
      }
      made = await MakeChange(_changes)(
        waiting,
        offline: offline,
        attempt: attempt,
      );
    } on Object catch (error, stack) {
      reportMistake(error, stack);
      return Err(UnexpectedFailure(error));
    }
    // Kept while the server was thought in reach: the next sync tells that
    // it is not, and sends the change as soon as it is.
    if (!offline && (made.valueOrNull?.isKept ?? false) && ref.mounted) {
      unawaited(sync.refresh());
    }
    return made;
  }

  /// Takes back the change kept under [id], unless it left the phone.
  Future<void> undo(String id) => _quietly(() => MakeChange(_changes).undo(id));

  /// Sends what waits, in order. Tells the changes the server has taken
  /// and the cache does not show yet ([settle] forgets them once it does),
  /// and whether one still waits for the network.
  Future<SentChanges> send() =>
      _sending ??= _send().whenComplete(() => _sending = null);

  Future<SentChanges> _send() async {
    final userId = ref.read(authUserIdProvider);
    if (userId == null) return (ids: const <String>[], isCut: false);
    final changes = _changes;
    final sender = ref.read(changeSenderProvider);
    final sent = await _quietly(() async {
      final reached = await SendWaitingChanges(changes, sender)(userId);
      return (
        ids: [
          for (final change in await changes.all())
            if (change.state == .sent) change.id,
        ],
        isCut: !reached,
      );
    });
    return sent ?? (ids: const <String>[], isCut: false);
  }

  /// Forgets the changes [sent] before a sync that brought everything: the
  /// cache now shows what the server made of them.
  Future<void> settle(List<String> sent) =>
      _quietly(() => _changes.remove(sent));

  /// Asks the server which kinds of change it takes late, and remembers it
  /// for the launches without a connection. Without an answer, what was
  /// known stays.
  Future<void> learnKinds() async {
    if (ref.read(authUserIdProvider) == null) return;
    final changes = _changes;
    final kinds = await guardRemote(
      ref.read(lateChangesRemoteProvider).offlineKinds,
    );
    if (kinds case Ok(:final value)) {
      await _quietly(
        () => changes.saveKinds({
          for (final name in value) ?ChangeKind.named(name),
        }),
      );
    }
  }

  /// How many changes are not on the server: those that wait, and those
  /// that came back.
  Future<int> unsaved() async {
    if (ref.read(authUserIdProvider) == null) return 0;
    final all = await _quietly(_changes.all) ?? const <WaitingChange>[];
    return all
        .where((c) => c.isTold && c.state != .sent && c.change is! LostChanges)
        .length;
  }

  /// Forgets the changes with [ids]: the user has read what became of them.
  Future<void> dismiss(Iterable<String> ids) =>
      _quietly(() => _changes.remove(ids));

  /// Sends again, under the same id, a change the server failed on.
  Future<void> retry(WaitingChange returned) async {
    final sync = ref.read(appSyncProvider.notifier);
    await _quietly(
      () => _changes.replace(
        WaitingChange(
          id: returned.id,
          userId: returned.userId,
          madeAt: returned.madeAt,
          change: returned.change,
          left: returned.left,
        ),
      ),
    );
    unawaited(sync.refresh());
  }

  /// Makes again a change that gave way to a choice made elsewhere, above
  /// that choice this time. Two quick taps make it once: a repayment would
  /// count twice.
  Future<Result<Made, Failure>> putBack(WaitingChange returned) =>
      _again[returned.id] ??= _putBack(returned).then((made) {
        if (!made.isOk) unawaited(_again.remove(returned.id));
        return made;
      });

  Future<Result<Made, Failure>> _putBack(WaitingChange returned) async {
    final change = switch (returned.change) {
      final PartsChange change => change.withSeen(null),
      final BalanceChange change => change.withSeen(null),
      final ShareChange change => change.withSeen(null),
      // Beside those the phone shows by now, and no other.
      final SettleChange change => change.withSeen(
        await seenSettlements(
          change.spaceId,
          from: change.fromUser,
          to: change.toUser,
        ),
      ),
      final change => change,
    };
    final made = switch (change) {
      // The way it went the first time: it is made once, or not at all.
      ShareChange() || SettleChange() => await _sendAgain(change),
      _ => await make(change, attempt: () => _online(change)),
    };
    if (made.isOk) await dismiss([returned.id]);
    return made;
  }

  /// Keeps [change] and sends it at once.
  Future<Result<Made, Failure>> _sendAgain(Change change) async {
    final userId = ref.read(authUserIdProvider);
    final sync = ref.read(appSyncProvider.notifier);
    final waiting = WaitingChange(
      id: ref.read(idsProvider).next(),
      userId: userId ?? '',
      madeAt: ref.read(clockProvider),
      change: change,
    );
    final made = userId == null
        ? null
        : await _quietly(() => MakeChange(_changes).keep(waiting));
    if (made == null) return const Err(UnexpectedFailure('not kept'));
    unawaited(sync.refresh());
    return Ok(made);
  }

  /// The repayments between two members of [spaceId] that the phone knows
  /// the server has.
  Future<List<String>> seenSettlements(
    String spaceId, {
    required String from,
    required String to,
  }) async => [
    for (final settlement
        in await ref
            .read(savedSharedExpensesRepositoryProvider)
            .watchSettlements(spaceId)
            .first)
      if (settlement.fromUser == from && settlement.toUser == to) settlement.id,
  ];

  /// Asks the server for [change] as the app does online.
  Future<Result<void, Failure>> _online(Change change) async {
    final transactions = ref.read(transactionsRepositoryProvider);
    final accounts = ref.read(accountsRepositoryProvider);
    switch (change) {
      case SortChange():
        return await transactions.setCategory(
          change.transactionId,
          change.categoryId,
          learn: true,
          applyToPast: change.applyToPast,
        );
      case SplitChange():
        return await transactions.split(change.transactionId, [
          for (final part in change.parts)
            (categoryId: part.categoryId, cents: part.cents ?? 0),
        ]);
      case BalanceChange():
        final account = (await accounts.watchAccounts().first)
            .where((account) => account.id == change.accountId)
            .firstOrNull;
        if (account == null) return const Err(NotFoundFailure());
        final saved = await accounts.updateManualAccount(
          accountId: account.id,
          name: account.name,
          kind: account.kind,
          balance: change.balance,
          institutionName: account.institutionName,
        );
        return saved.isOk ? await accounts.refresh() : saved;
      case ShareChange() || SettleChange() || ReadChange() || LostChanges():
        return const Ok(null);
    }
  }
}
