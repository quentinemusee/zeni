import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home/domain/entities/month_timeline.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'home_providers.g.dart';

/// The balance header in the currency of the budgets, or in the only one
/// there is.
@riverpod
BalanceHeader? mainBalanceHeader(Ref ref) {
  final headers = ref.watch(balanceHeaderProvider).value ?? const [];
  return headers
          .where((header) => header.balance.currency == Currency.eur)
          .firstOrNull ??
      headers.firstOrNull;
}

/// The current month as a line to travel along, `null` until it is synced.
@riverpod
MonthTimeline? monthTimeline(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final overview = ref.watch(currentBudgetOverviewProvider).value;
  final header = ref.watch(mainBalanceHeaderProvider);
  if (space == null || overview == null || header == null) return null;
  // The accounts whose balance is in the header.
  final counted = {
    for (final account in ref.watch(accountsProvider).value ?? <Account>[])
      if (account.kind == AccountKind.checking &&
          (account.spaceId == space.id || space.combinedView))
        account.id: account,
  };
  final detailed = {
    for (final account in ref.watch(accountsWithOperationsProvider)) account.id,
  };
  final currency = header.balance.currency;
  return MonthTimeline.build(
    header: header,
    startsOn: overview.startsOn,
    endsOn: overview.endsOn,
    today: ref.watch(clockProvider),
    spent:
        overview.summaries
            .where((summary) => summary.spent.currency == currency)
            .firstOrNull
            ?.spent ??
        Money.zero(currency),
    budget: overview.totalBudget?.available,
    transactions: ref.watch(transactionsProvider).value ?? const [],
    series: ref.watch(recurringSeriesProvider).value ?? const [],
    spentCents: ref.watch(spentCentsProvider),
    movesBalance: (transaction) {
      final account = counted[transaction.accountId];
      return account != null &&
          // Without an expected balance, the bank does not count them yet.
          (!transaction.isPending || account.expectedBalance != null);
    },
    balanceIsComplete: counted.values.every(
      (account) => account.isManual || detailed.contains(account.id),
    ),
  );
}

/// The transactions to sort of the space: those of the current month, and
/// how many older ones there are.
@riverpod
({int thisMonth, int older}) sortCounts(Ref ref) {
  final toSort = ref.watch(transactionsToSortProvider);
  final month = ref.watch(currentBudgetMonthProvider);
  final startDay = ref.watch(currentSpaceProvider).value?.budgetMonthStartDay;
  if (month == null || startDay == null) return (thisMonth: 0, older: 0);
  final current = toSort
      .where(
        (transaction) =>
            BudgetMonth.containing(transaction.bookedAt, startDay: startDay) ==
            month,
      )
      .length;
  return (thisMonth: current, older: toSort.length - current);
}

/// The requests of [spaceId] that wait for the answer of the user.
@riverpod
List<SpaceRequest> requestsForMe(Ref ref, String spaceId) {
  final me = ref.watch(authUserIdProvider).value;
  if (me == null) return const [];
  return [
    for (final request
        in ref.watch(spaceRequestsProvider(spaceId)).value ??
            const <SpaceRequest>[])
      if (request.awaits(me)) request,
  ];
}

/// The payments of [spaceId] that the user has to make or to receive.
@riverpod
List<SettleTransfer> myTransfers(Ref ref, String spaceId) {
  final me = ref.watch(authUserIdProvider).value;
  return [
    for (final transfer
        in ref.watch(settlePlanProvider(spaceId)).value ??
            const <SettleTransfer>[])
      if (transfer.fromUser == me || transfer.toUser == me) transfer,
  ];
}

/// Whether something waits for the user in [spaceId].
@riverpod
bool spaceNeedsMe(Ref ref, String spaceId) =>
    ref.watch(requestsForMeProvider(spaceId)).isNotEmpty ||
    ref
        .watch(myTransfersProvider(spaceId))
        .any(
          (transfer) =>
              transfer.fromUser == ref.watch(authUserIdProvider).value,
        );
