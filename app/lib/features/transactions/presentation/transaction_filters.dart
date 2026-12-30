import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_query.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// What the accounts choice is, in a few words.
String accountsLabel(
  AppLocalizations l10n,
  Set<String> ids,
  List<Account> accounts,
) {
  if (ids.isEmpty) return l10n.transactionsAllAccounts;
  if (ids.length == 1) {
    final account = accounts.where((a) => a.id == ids.first).firstOrNull;
    if (account != null) return account.name;
  }
  return l10n.transactionsAccountsSelected(ids.length);
}

/// The name of a length of period; `null` is every date.
String spanLabel(AppLocalizations l10n, PeriodSpan? span) => switch (span) {
  null => l10n.transactionsPeriodAll,
  PeriodSpan.month => l10n.transactionsPeriodMonth,
  PeriodSpan.twoMonths => l10n.transactionsPeriodTwoMonths,
  PeriodSpan.quarter => l10n.transactionsPeriodQuarter,
  PeriodSpan.semester => l10n.transactionsPeriodSemester,
  PeriodSpan.year => l10n.transactionsPeriodYear,
};

/// The months a period covers; `null` is every date.
String periodLabel(
  AppLocalizations l10n,
  TransactionPeriod? period,
  DateTime today,
) {
  if (period == null) return l10n.transactionsPeriodAll;
  String month(BudgetMonth month, {required bool withYear}) =>
      (withYear
              ? DateFormat.yMMMM(l10n.localeName)
              : DateFormat.MMMM(l10n.localeName))
          .format(month.key);
  return period.span == PeriodSpan.month
      ? l10n.formatMonth(period.first.key, today).capitalized
      : l10n
            .transactionsPeriodRange(
              month(
                period.first,
                withYear: period.first.year != period.last.year,
              ),
              month(period.last, withYear: true),
            )
            .capitalized;
}

/// How the app read [part] of a search. An amount has the currency it was
/// typed with, and none when it is looked for in all of them.
String queryPartLabel(BuildContext context, QueryPart part) {
  final l10n = context.l10n;
  // What the user typed is no secret, even with the amounts hidden.
  String money(int cents) => switch (part) {
    AmountPart(:final currency?) => l10n.formatMoney(
      Money(currency.decimalDigits == 0 ? cents ~/ 100 : cents, currency),
    ),
    _ => l10n.formatHundredths(cents),
  };
  return switch (part) {
    AmountPart(:final int minCents, :final int maxCents)
        when minCents == maxCents =>
      money(minCents),
    AmountPart(:final int minCents, :final int maxCents) => l10n.queryBetween(
      money(minCents),
      money(maxCents),
    ),
    AmountPart(:final int minCents) => l10n.queryAtLeast(money(minCents)),
    AmountPart(:final maxCents) => l10n.queryAtMost(money(maxCents ?? 0)),
    DatePart(:final DateTime from, :final DateTime to) when from == to =>
      l10n.formatDate(from),
    DatePart(:final DateTime from, :final DateTime to)
        when from.day == 1 && to == DateTime(from.year, from.month + 1, 0) =>
      l10n.formatMonthOfYear(from).capitalized,
    DatePart(:final DateTime from, :final DateTime to) => l10n.queryDays(
      l10n.formatDate(from),
      l10n.formatDate(to),
    ),
    DatePart(:final DateTime from) => l10n.queryFrom(l10n.formatDate(from)),
    DatePart(:final to) => l10n.queryUntil(
      to == null ? '' : l10n.formatDate(to),
    ),
    DirectionPart(incoming: true) => l10n.flowIncome,
    DirectionPart(incoming: false) => l10n.flowSpending,
  };
}

/// What moved: coming in with a plus sign, going out with a minus sign.
class FlowTotals extends ConsumerWidget {
  /// Creates the totals.
  const new({required this.incoming, required this.outgoing, super.key});

  /// What came in.
  final Money incoming;

  /// What went out, positive.
  final Money outgoing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    Widget total(String label, String amount) => Text.rich(
      TextSpan(
        text: '$label ',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
        children: [
          TextSpan(
            text: amount,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        if (!outgoing.isZero || incoming.isZero)
          total(l10n.flowOut, context.money(outgoing)),
        if (!incoming.isZero) total(l10n.flowIn, context.money(incoming)),
      ],
    );
  }
}

/// Chooses the accounts shown, one by one or a whole bank at once. Without a
/// choice every account shows, so that one tap is enough to single one out.
class AccountPicker extends ConsumerWidget {
  /// Creates the picker.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final accounts = ref.watch(accountsWithOperationsProvider);
    final selected = ref.watch(
      transactionFilterStateProvider.select((filter) => filter.accountIds),
    );
    void choose(Set<String> ids) => ref
        .read(transactionFilterStateProvider.notifier)
        .showAccounts(accounts.every((a) => ids.contains(a.id)) ? {} : ids);
    void toggle(Set<String> ids) => choose(
      selected.containsAll(ids)
          ? selected.difference(ids)
          : selected.union(ids),
    );
    final banks = <String, List<Account>>{};
    for (final account in accounts) {
      banks
          .putIfAbsent(
            account.institutionName ?? l10n.transactionsAccountsOtherBank,
            () => [],
          )
          .add(account);
    }
    Widget tile(Account account, {String? bank}) => CheckboxListTile(
      contentPadding: EdgeInsets.only(left: bank == null ? 40 : 16, right: 16),
      title: Text(account.name),
      subtitle: bank == null ? null : Text(bank),
      value: selected.contains(account.id),
      onChanged: (_) => toggle({account.id}),
    );
    return ListView(
      shrinkWrap: true,
      children: [
        ListTile(
          title: Text(
            l10n.transactionsAccountsTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        CheckboxListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          title: Text(l10n.transactionsAllAccounts),
          value: selected.isEmpty,
          onChanged: (_) => choose({}),
        ),
        for (final MapEntry(key: bank, value: members) in banks.entries)
          // A line for the bank only helps to take several accounts at once.
          if (banks.length == 1 || members.length == 1)
            for (final account in members) tile(account, bank: bank)
          else ...[
            CheckboxListTile(
              tristate: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 16),
              title: Text(bank, style: Theme.of(context).textTheme.titleSmall),
              value: members.every((a) => selected.contains(a.id))
                  ? true
                  : members.any((a) => selected.contains(a.id))
                  ? null
                  : false,
              onChanged: (_) => toggle({for (final a in members) a.id}),
            ),
            for (final account in members) tile(account),
          ],
      ],
    );
  }
}
