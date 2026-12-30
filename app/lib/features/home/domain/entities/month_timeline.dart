import 'dart:math';

import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// A day of the budget month, past or to come.
@immutable
final class TimelineDay {
  /// Creates a day.
  const new({
    required this.date,
    required this.balance,
    required this.spent,
    this.transactions = const [],
    this.expected = const [],
  });

  /// The day.
  final DateTime date;

  /// The balance at the end of the day, expected for a day to come; `null`
  /// when some of the past movements cannot be seen.
  final Money? balance;

  /// What is spent since the month started, expected for a day to come.
  final Money spent;

  /// The transactions of a past day.
  final List<AccountTransaction> transactions;

  /// The recurring operations due on a day to come.
  final List<RecurringSeries> expected;
}

/// The budget month as a line one can travel along: what was spent and what
/// remained on each past day, and what is expected on the days to come.
///
/// The server's figures of today are its anchor: the past is today minus
/// what happened since, the future is today plus what is due. It never
/// computes a total of its own, so it always agrees with them.
@immutable
final class MonthTimeline {
  const new _({
    required this.days,
    required this.todayIndex,
    required this.limit,
    required this.available,
    required this.hasBudget,
  });

  /// Builds the timeline of the month from [startsOn] to [endsOn].
  ///
  /// [header] and [spent] are the server's figures of [today]; [budget] is
  /// what the total budget allows, if there is one: in another currency than
  /// the [header], it says nothing of this month. The days take their
  /// detail from [transactions], those of the space, and from [series], what
  /// comes back: [spentCents] tells what a transaction adds to the spending
  /// and [movesBalance] whether the balance of [header] includes it; both are
  /// needed with them. The past balances are left out unless
  /// [balanceIsComplete].
  factory build({
    required BalanceHeader header,
    required DateTime startsOn,
    required DateTime endsOn,
    required DateTime today,
    required Money spent,
    required Money? budget,
    Iterable<AccountTransaction> transactions = const [],
    Iterable<RecurringSeries> series = const [],
    int Function(AccountTransaction transaction)? spentCents,
    bool Function(AccountTransaction transaction)? movesBalance,
    bool balanceIsComplete = true,
  }) {
    final currency = header.balance.currency;
    final allowed = budget?.currency == currency ? budget : null;
    final first = _utc(startsOn);
    final length = max(1, _utc(endsOn).difference(first).inDays + 1);
    final now = _utc(today).difference(first).inDays.clamp(0, length - 1);
    int indexOf(DateTime date) => _utc(date).difference(first).inDays;

    // What moved on each day; whatever is dated after today is already in
    // today's figures.
    final byDay = List.generate(length, (_) => <AccountTransaction>[]);
    final moved = List.filled(length, 0);
    final spentOn = List.filled(length, 0);
    for (final transaction in transactions) {
      if (transaction.amount.currency != currency) continue;
      final index = indexOf(transaction.bookedAt);
      if (index < 0) continue;
      final day = min(index, now);
      final cents = spentCents!(transaction);
      final moves = movesBalance!(transaction);
      if (moves) moved[day] += transaction.amount.cents;
      spentOn[day] += cents;
      if (moves || cents != 0) byDay[day].add(transaction);
    }

    // What is late is expected from tomorrow, or today on the last day.
    final due = List.generate(length, (_) => <RecurringSeries>[]);
    for (final item in series) {
      if (!item.expected || item.amount.currency != currency) continue;
      final index = indexOf(item.nextDueOn);
      due[index.clamp(min(now + 1, length - 1), length - 1)].add(item);
    }

    final balances = List.filled(length, header.balance.cents);
    final totals = List.filled(length, spent.cents);
    for (var i = now - 1; i >= 0; i--) {
      balances[i] = balances[i + 1] - moved[i + 1];
      totals[i] = max(0, totals[i + 1] - spentOn[i + 1]);
    }
    for (var i = now + 1; i < length; i++) {
      final amounts = due[i].map((item) => item.amount.cents);
      balances[i] = amounts.fold(balances[i - 1], (a, b) => a + b);
      totals[i] = amounts
          .where((cents) => cents < 0)
          .fold(totals[i - 1], (a, b) => a - b);
    }
    if (now < length - 1) balances[length - 1] = header.monthEnd.cents;

    return MonthTimeline._(
      days: [
        for (var i = 0; i < length; i++)
          TimelineDay(
            date: DateTime(startsOn.year, startsOn.month, startsOn.day + i),
            balance: i < now && !balanceIsComplete
                ? null
                : Money(balances[i], currency),
            spent: Money(totals[i], currency),
            transactions: byDay[i],
            expected: due[i],
          ),
      ],
      todayIndex: now,
      limit:
          allowed ??
          Money(spent.cents + max(0, header.available.cents), currency),
      available: header.available,
      hasBudget: allowed != null,
    );
  }

  static DateTime _utc(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  /// Every day of the budget month.
  final List<TimelineDay> days;

  /// The place of today in [days].
  final int todayIndex;

  /// What the month can spend: its total budget or, without one, what is
  /// spent plus what is still available.
  final Money limit;

  /// What can still be spent, computed by the server.
  final Money available;

  /// Whether [limit] is a budget the user set.
  final bool hasBudget;

  /// Today.
  TimelineDay get today => days[todayIndex];

  /// The days left, today included.
  int get daysLeft => days.length - todayIndex;

  /// The share of [limit] spent on the day at [index]; above 1 when it is
  /// exceeded.
  double spentShare(int index) {
    final spent = days[index].spent.cents;
    if (limit.cents <= 0) return spent > 0 ? 1.01 : 0;
    return max(0, spent / limit.cents);
  }

  /// The share of the month elapsed at the end of the day at [index].
  double elapsedShare(int index) => (index + 1) / days.length;

  /// Where the spending of today stands, by the same rule as the budgets.
  BudgetStatus get status {
    if (spentShare(todayIndex) > 1 || available.isNegative) {
      return BudgetStatus.over;
    }
    return spentShare(todayIndex) > elapsedShare(todayIndex)
        ? BudgetStatus.ahead
        : BudgetStatus.onTrack;
  }

  /// What can be spent each day left, today included, without going over
  /// what is available nor over the budget; never negative.
  Money get perDay {
    final left = min(available.cents, _budgetLeft);
    return Money(max(0, left) ~/ daysLeft, available.currency);
  }

  /// Whether the budget, rather than what is available, sets [perDay].
  bool get budgetSetsPace =>
      hasBudget && !available.isNegative && _budgetLeft < available.cents;

  int get _budgetLeft => limit.cents - today.spent.cents;
}
