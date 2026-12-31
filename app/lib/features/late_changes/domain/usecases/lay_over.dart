import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';

// The cache only ever holds what the server said. What the user changed
// since shows above it, as long as the server has not answered for it:
// nothing here adds amounts up.

/// The [saved] transactions as the user left them: sorted, split and shared
/// as the [changes] kept on the phone say.
List<AccountTransaction> layOverTransactions(
  List<AccountTransaction> saved,
  List<WaitingChange> changes,
) {
  final shown = {for (final transaction in saved) transaction.id: transaction};
  void put(
    String id,
    String? categoryId,
    int count, {
    required bool manual,
    ({String? spaceId, String? payerId})? sharing,
  }) {
    final transaction = shown[id];
    if (transaction == null) return;
    final (:spaceId, :payerId) =
        sharing ??
        (spaceId: transaction.sharedSpaceId, payerId: transaction.paidBy);
    shown[id] = AccountTransaction(
      id: transaction.id,
      accountId: transaction.accountId,
      spaceId: transaction.spaceId,
      bookedAt: transaction.bookedAt,
      amount: transaction.amount,
      rawLabel: transaction.rawLabel,
      wholeLabel: transaction.wholeLabel,
      normalizedLabel: transaction.normalizedLabel,
      counterparty: transaction.counterparty,
      isPending: transaction.isPending,
      isTransfer: transaction.isTransfer,
      splitCount: count,
      categoryId: categoryId,
      manuallyCategorized: manual,
      sharedSpaceId: spaceId,
      paidBy: payerId,
    );
  }

  for (final WaitingChange(:change) in changes.where((c) => c.isLive)) {
    if (change case ShareChange(:final wanted) when !change.keepsParts) {
      // Its categories are for the server to find: in the group, or back in
      // the space of the user.
      final whole = shown[change.transactionId]?.amount.cents == wanted.cents;
      put(
        change.transactionId,
        null,
        whole || !wanted.isShared ? 1 : 2,
        manual: false,
        sharing: (
          spaceId: wanted.spaceId,
          payerId: wanted.isShared ? change.payerId : null,
        ),
      );
    }
    if (change is! PartsChange) continue;
    if (change is SortChange && change.applyToPast) {
      // Only those a rule could still move, as the server decides.
      for (final id in change.also) {
        final twin = shown[id];
        if (twin == null || twin.manuallyCategorized || twin.isSplit) continue;
        put(id, change.categoryId, 1, manual: false);
      }
    }
    final parts = change.wanted;
    put(
      change.transactionId,
      parts.length == 1 ? parts.single.categoryId : null,
      parts.length,
      manual: true,
    );
  }
  return [for (final transaction in saved) shown[transaction.id]!];
}

/// The parts of [transactionId], [saved] in the cache, as the user left them.
List<TransactionSplit> layOverSplits(
  String transactionId,
  List<TransactionSplit> saved,
  List<WaitingChange> changes,
) => _partsOf(changes)[transactionId] ?? saved;

/// The parts of the split and shared transactions, [saved] in the cache, as
/// the user left them: a transaction that is sorted has none any more, nor
/// one just shared or taken back.
Map<String, List<TransactionSplit>> layOverParts(
  Map<String, List<TransactionSplit>> saved,
  List<WaitingChange> changes,
) {
  final left = _partsOf(changes);
  return {
    for (final MapEntry(:key, :value) in saved.entries)
      if (!left.containsKey(key)) key: value,
    for (final MapEntry(:key, :value) in left.entries)
      if (value.length > 1) key: value,
  };
}

/// The parts each transaction gets from the last change that waits for it,
/// the smallest amount first as the cache gives them; none when only the
/// server can tell them.
Map<String, List<TransactionSplit>> _partsOf(List<WaitingChange> changes) => {
  for (final WaitingChange(:id, :change) in changes.where((c) => c.isLive))
    if (change is ShareChange && !change.keepsParts)
      change.transactionId: const []
    else if (change is PartsChange)
      change.transactionId: [
        for (final (index, part) in change.wanted.indexed)
          TransactionSplit(
            id: '$id-$index',
            transactionId: change.transactionId,
            categoryId: part.categoryId,
            amount: Money(
              part.cents ?? change.amount.cents,
              change.amount.currency,
            ),
          ),
      ]..sort((a, b) => a.amount.cents.compareTo(b.amount.cents)),
};

/// The [saved] accounts with the balances the user noted since.
List<Account> layOverAccounts(
  List<Account> saved,
  List<WaitingChange> changes,
) {
  final noted = {
    for (final waiting in changes.where((c) => c.isLive))
      if (waiting.change case final BalanceChange change)
        change.accountId: (balance: change.balance, at: waiting.madeAt),
  };
  return [
    for (final account in saved)
      switch (noted[account.id]) {
        null => account,
        (:final balance, :final at) => Account(
          id: account.id,
          spaceId: account.spaceId,
          kind: account.kind,
          name: account.name,
          balance: balance,
          connectionId: account.connectionId,
          institutionName: account.institutionName,
          ibanMasked: account.ibanMasked,
          balanceAt: at,
          expectedBalance: account.expectedBalance,
          isCard: account.isCard,
        ),
      },
  ];
}

/// The [saved] shared expenses as the user left them. The parts of one shared
/// with the split of its group are not known: it has none.
List<SharedExpense> layOverExpenses(
  List<SharedExpense> saved,
  List<WaitingChange> changes,
) {
  final shown = {for (final expense in saved) expense.transactionId: expense};
  for (final WaitingChange(:change) in changes.where((c) => c.isLive)) {
    if (change is! ShareChange) continue;
    final ShareChange(:transactionId, :wanted, :currency) = change;
    if (wanted case Sharing(:final spaceId?, :final cents?)) {
      shown[transactionId] = (
        transactionId: transactionId,
        spaceId: spaceId,
        amount: Money(cents, currency),
        payerId: change.payerId,
        balanced: change.balanced,
        shares: [
          for (final share in wanted.shares ?? const <Never>[])
            (userId: share.userId, amount: Money(share.cents, currency)),
        ],
      );
    } else {
      shown.remove(transactionId);
    }
  }
  return shown.values.toList();
}

/// The [saved] repayments of [spaceId], the newest first, with those the user
/// noted since, each under the id of its change. The debts they settle stay
/// as the server said: it works them out.
List<Settlement> layOverSettlements(
  String spaceId,
  List<Settlement> saved,
  List<WaitingChange> changes,
) => [
  for (final WaitingChange(:id, :madeAt, :change) in changes.reversed.where(
    (c) => c.isLive,
  ))
    if (change is SettleChange &&
        change.spaceId == spaceId &&
        !saved.any((settlement) => _isTaken(change, settlement)))
      (
        id: id,
        spaceId: spaceId,
        fromUser: change.fromUser,
        toUser: change.toUser,
        amount: change.amount,
        transactionId: null,
        createdAt: madeAt,
      ),
  ...saved,
];

/// Whether [settlement] is what the server made of [change]: a sync may bring
/// it just before the change is forgotten.
bool _isTaken(SettleChange change, Settlement settlement) =>
    settlement.fromUser == change.fromUser &&
    settlement.toUser == change.toUser &&
    settlement.amount == change.amount &&
    !change.seen.contains(settlement.id);

/// The [saved] alerts, read up to where the user saw them.
List<AppNotification> layOverInbox(
  List<AppNotification> saved,
  List<WaitingChange> changes,
) {
  final seen = [
    for (final WaitingChange(:change) in changes.where((c) => c.isLive))
      if (change is ReadChange) change.until,
  ];
  bool isSeen(AppNotification notification) =>
      seen.any((until) => !notification.createdAt.isAfter(until));
  return [
    for (final notification in saved)
      if (notification.isRead || !isSeen(notification))
        notification
      else
        AppNotification(
          id: notification.id,
          event: notification.event,
          createdAt: notification.createdAt,
          isRead: true,
          spaceId: notification.spaceId,
        ),
  ];
}

/// The spaces whose figures do not count the changes kept on the phone: the
/// server works them out, once it has them.
Set<String> touchedSpaces(List<WaitingChange> changes) => {
  for (final WaitingChange(:change) in changes.where((c) => c.isLive))
    ...change.spaceIds,
};

/// What the changes kept on the phone are about: the transactions, with
/// those that follow them, the accounts and the debts.
Set<String> targetsOf(List<WaitingChange> changes) => {
  for (final WaitingChange(:change) in changes.where((c) => c.isLive)) ...[
    if (change is! ReadChange) change.about,
    if (change is SortChange && change.applyToPast) ...change.also,
  ],
};
