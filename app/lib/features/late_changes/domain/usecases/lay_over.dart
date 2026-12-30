import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';

// The cache only ever holds what the server said. What the user changed
// since shows above it, as long as the server has not answered for it:
// nothing here adds amounts up.

/// The [saved] transactions as the user left them: sorted and split as the
/// [changes] kept on the phone say.
List<AccountTransaction> layOverTransactions(
  List<AccountTransaction> saved,
  List<WaitingChange> changes,
) {
  final shown = {for (final transaction in saved) transaction.id: transaction};
  void put(String id, String? categoryId, int count, {required bool manual}) {
    final transaction = shown[id];
    if (transaction == null) return;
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
      sharedSpaceId: transaction.sharedSpaceId,
      paidBy: transaction.paidBy,
    );
  }

  for (final WaitingChange(:change) in changes.where((c) => c.isLive)) {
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

/// The parts of the split transactions, [saved] in the cache, as the user
/// left them: a transaction that is sorted has none any more.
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
/// the smallest amount first as the cache gives them.
Map<String, List<TransactionSplit>> _partsOf(List<WaitingChange> changes) => {
  for (final WaitingChange(:id, :change) in changes.where((c) => c.isLive))
    if (change is PartsChange)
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
    ?change.spaceId,
};

/// What the changes kept on the phone are about: the transactions, with
/// those that follow them, and the accounts.
Set<String> targetsOf(List<WaitingChange> changes) => {
  for (final WaitingChange(:change) in changes.where((c) => c.isLive)) ...[
    if (change is! ReadChange) change.target,
    if (change is SortChange && change.applyToPast) ...change.also,
  ],
};
