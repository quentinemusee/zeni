import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/data/contributions_data_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'contributions_providers.g.dart';

/// The contributions to the joint account of [spaceId], from the cache.
@riverpod
Stream<Contributions?> contributions(Ref ref, String spaceId) =>
    ref.watch(contributionsRepositoryProvider).watch(spaceId);

/// The current accounts of the group shown: the contributions go there.
@riverpod
List<Account> jointAccounts(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  return [
    if (space != null && !space.isPersonal)
      for (final account in ref.watch(accountsProvider).value ?? <Account>[])
        if (account.spaceId == space.id &&
            account.kind == AccountKind.checking &&
            !account.isCard)
          account,
  ];
}

/// Whether a bank tells what arrives on the joint account of the group shown:
/// nobody can be late on an account kept by hand.
@riverpod
bool jointAccountIsRead(Ref ref) =>
    ref.watch(jointAccountsProvider).any((account) => !account.isManual);

/// Whether Zeni can tell who paid for [month]: a bank reads the joint account,
/// or what was entered by hand tells it.
@riverpod
bool contributionsAreSeen(Ref ref, BudgetMonth month) =>
    ref.watch(jointAccountIsReadProvider) ||
    (ref.watch(shownContributionsProvider)?.of(month) ?? const []).any(
      (part) => part.isLate || !(part.received + part.extra).isZero,
    );

/// The contributions of the group shown; `null` when there is nothing to say
/// about them: no joint account and no plan, or a server that does not know
/// about them yet.
@riverpod
Contributions? shownContributions(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  if (space == null || space.isPersonal) return null;
  final contributions = ref.watch(contributionsProvider(space.id)).value;
  if (contributions == null) return null;
  return contributions.plans.isEmpty && ref.watch(jointAccountsProvider).isEmpty
      ? null
      : contributions;
}

/// The members of [spaceId], the user first, with the incomes the server
/// divides by: those they show each other. The user's own changes at once,
/// before the members are fetched again.
@riverpod
List<SpaceMember> contributingMembers(Ref ref, String spaceId) {
  final me = ref.watch(authUserIdProvider);
  final profile = ref.watch(currentProfileProvider).value;
  final members =
      ref.watch(spaceMembersProvider(spaceId)).value ?? const <SpaceMember>[];
  return [
    for (final member in members)
      if (member.userId == me)
        member.withIncome(
          (profile?.showsIncome ?? false) ? profile!.income : null,
        ),
    for (final member in members)
      if (member.userId != me) member,
  ];
}

/// The request to change the contributions of [spaceId] that waits, if any.
@riverpod
SpaceRequest? askedContributions(Ref ref, String spaceId) =>
    [...?ref.watch(spaceRequestsProvider(spaceId)).value]
        .where(
          (request) =>
              request.kind == SpaceRequestKind.contributionPlan &&
              request.status == SpaceRequestStatus.pending,
        )
        .firstOrNull;

/// The transfers to the joint account of the group shown, by id.
@riverpod
Map<String, AccountTransaction> contributionTransactions(Ref ref) {
  final transfers = ref.watch(shownContributionsProvider)?.transfers;
  return {
    if (transfers != null && transfers.isNotEmpty)
      for (final transaction
          in ref.watch(transactionsProvider).value ??
              const <AccountTransaction>[])
        if (transfers.containsKey(transaction.id)) transaction.id: transaction,
  };
}

/// The transfers that several members may have sent, newest first: the user
/// says who did.
@riverpod
List<AccountTransaction> unknownTransfers(Ref ref) {
  final unknown = ref.watch(shownContributionsProvider)?.unknownTransfers;
  final transactions = ref.watch(contributionTransactionsProvider);
  return [...?unknown?.map((id) => transactions[id]).nonNulls]..sort((a, b) {
    final newest = b.bookedAt.compareTo(a.bookedAt);
    return newest != 0 ? newest : a.id.compareTo(b.id);
  });
}

/// The part of the user that is late, `null` when none is.
@riverpod
MemberContribution? lateContribution(Ref ref) {
  final me = ref.watch(authUserIdProvider);
  final month = ref.watch(currentBudgetMonthProvider);
  if (me == null || month == null) return null;
  return ref.watch(shownContributionsProvider)?.lateOf(me, current: month);
}

/// The month the contributions show first: this one, or the next one when
/// nothing is asked before.
@riverpod
BudgetMonth? contributionMonth(Ref ref) {
  final space = ref.watch(currentSpaceProvider).value;
  final current = ref.watch(currentBudgetMonthProvider);
  if (space == null || current == null) return null;
  final contributions = ref.watch(contributionsProvider(space.id)).value;
  return contributions?.latestPlan != null &&
          contributions?.planOf(current) == null
      ? current.next
      : current;
}

/// What the user earns each month as their personal accounts tell it, `null`
/// when nothing comes in regularly.
@riverpod
Stream<Money?> regularIncome(Ref ref) {
  final personal = ref.watch(personalSpaceProvider).value;
  if (personal == null) return Stream.value(null);
  return ref
      .watch(provisionsRepositoryProvider)
      .watchRecurring(personal.id)
      .map(incomeOf);
}

/// What comes in with [series] each month, in euros: the income a member
/// declares has no other currency.
Money? incomeOf(List<RecurringSeries> series) {
  final incomes = [
    for (final RecurringSeries(:amount) in series)
      if (amount.cents > 0 && amount.currency == Currency.eur) amount,
  ];
  return incomes.isEmpty ? null : incomes.reduce((sum, amount) => sum + amount);
}
