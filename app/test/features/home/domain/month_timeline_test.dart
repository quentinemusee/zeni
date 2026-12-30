import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/home/domain/entities/month_timeline.dart';
import 'package:zeni/features/home/domain/entities/upcoming_item.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

AccountTransaction transaction(
  int day,
  int cents, {
  String account = 'checking',
  Currency currency = Currency.eur,
  int month = 12,
}) => AccountTransaction(
  id: '$month-$day-$cents',
  accountId: account,
  spaceId: 's',
  bookedAt: DateTime(2026, month, day),
  amount: Money(cents, currency),
  rawLabel: '',
  normalizedLabel: '',
);

RecurringSeries series(
  int day,
  int cents, {
  bool expected = true,
  Currency currency = Currency.eur,
}) => RecurringSeries(
  signature: 'S$day',
  accountId: 'checking',
  amount: Money(cents, currency),
  lastBookedOn: DateTime(2026, 11, day),
  nextDueOn: DateTime(2026, 12, day),
  expected: expected,
);

/// Balance 1 000 €, 300 € reserved, 80 € of debits and 20 € of credits to
/// come.
BalanceHeader header({int available = 62000, int monthEnd = 94000}) =>
    BalanceHeader(
      balance: const Money.eur(100000),
      reserved: const Money.eur(30000),
      plannedOut: const Money.eur(8000),
      plannedIn: const Money.eur(2000),
      available: Money.eur(available),
      monthEnd: Money.eur(monthEnd),
    );

MonthTimeline timeline({
  BalanceHeader? balance,
  DateTime? today,
  DateTime? endsOn,
  int spent = 40000,
  int? budget,
  List<AccountTransaction> transactions = const [],
  List<RecurringSeries> expected = const [],
  bool complete = true,
}) => MonthTimeline.build(
  header: balance ?? header(),
  startsOn: DateTime(2026, 12),
  endsOn: endsOn ?? DateTime(2026, 12, 10),
  today: today ?? DateTime(2026, 12, 6, 18),
  spent: Money.eur(spent),
  budget: budget == null ? null : Money.eur(budget),
  transactions: transactions,
  series: expected,
  spentCents: (t) => t.amount.isNegative ? -t.amount.cents : 0,
  movesBalance: (t) => t.accountId == 'checking',
  balanceIsComplete: complete,
);

void main() {
  group('MonthTimeline', () {
    test('goes back in time from the figures of today', () {
      final month = timeline(
        transactions: [
          transaction(6, -5000),
          transaction(5, 20000),
          // A card whose purchases leave the account later.
          transaction(4, -10000, account: 'card'),
          transaction(4, 0),
          transaction(2, -30000, currency: Currency('USD')),
          transaction(30, -30000, month: 11),
        ],
      );
      expect(month.days, hasLength(10));
      expect(month.todayIndex, 5);
      expect(month.today.date, DateTime(2026, 12, 6));
      expect(month.today.balance, const Money.eur(100000));
      expect(month.today.spent, const Money.eur(40000));
      expect(month.days[4].balance, const Money.eur(105000));
      expect(month.days[4].spent, const Money.eur(35000));
      expect(month.days[3].balance, const Money.eur(85000));
      expect(month.days[3].spent, const Money.eur(35000));
      expect(month.days[2].spent, const Money.eur(25000));
      expect(month.days[0].balance, const Money.eur(85000));
      // The transaction in dollars and the one that moves nothing are not
      // listed.
      expect(month.days[1].transactions, isEmpty);
      expect(month.days[3].transactions, hasLength(2));
    });

    test('never shows negative spending', () {
      final month = timeline(
        spent: 1000,
        transactions: [transaction(6, -5000)],
      );
      expect(month.days.first.spent, const Money.eur(0));
    });

    test('counts what is dated after today as of today', () {
      final month = timeline(transactions: [transaction(9, -5000)]);
      expect(month.today.transactions, hasLength(1));
      expect(month.days[4].balance, const Money.eur(105000));
      expect(month.days[8].transactions, isEmpty);
    });

    test('hides past balances it cannot know', () {
      final month = timeline(complete: false);
      expect(month.days[4].balance, isNull);
      expect(month.today.balance, const Money.eur(100000));
      expect(month.days[6].balance, isNotNull);
    });

    test('goes forward with what is expected', () {
      final month = timeline(
        expected: [
          series(8, -5000),
          series(9, 2000),
          // Late: expected from tomorrow.
          series(3, -3000),
          // After the end of the month.
          series(12, -100),
          series(8, -9000, expected: false),
          series(8, -9000, currency: Currency('USD')),
        ],
      );
      expect(month.days[6].expected.single.signature, 'S3');
      expect(month.days[6].balance, const Money.eur(97000));
      expect(month.days[6].spent, const Money.eur(43000));
      expect(month.days[7].balance, const Money.eur(92000));
      expect(month.days[8].balance, const Money.eur(94000));
      expect(month.days[8].spent, const Money.eur(48000));
      expect(month.days[9].expected.single.signature, 'S12');
      // The server's figure closes the month.
      expect(month.days.last.balance, const Money.eur(94000));
    });

    test('expects what is late today on the last day', () {
      final month = timeline(
        today: DateTime(2026, 12, 10),
        expected: [series(8, -5000)],
      );
      expect(month.today.expected, hasLength(1));
      expect(month.today.balance, const Money.eur(100000));
      expect(month.daysLeft, 1);
    });

    test('stays in the month when today is out of it', () {
      expect(timeline(today: DateTime(2027)).todayIndex, 9);
      expect(timeline(today: DateTime(2026, 11)).todayIndex, 0);
      expect(timeline(endsOn: DateTime(2026, 11, 2)).days, hasLength(1));
    });

    test('compares the spending with what the month can spend', () {
      final month = timeline();
      expect(month.hasBudget, isFalse);
      // 400 € spent and 620 € available.
      expect(month.limit, const Money.eur(102000));
      expect(month.spentShare(month.todayIndex), closeTo(0.392, 0.001));
      expect(month.elapsedShare(month.todayIndex), 0.6);
      expect(month.elapsedShare(9), 1);
      expect(month.status, BudgetStatus.onTrack);
      expect(month.available, const Money.eur(62000));
      // 620 € over 5 days.
      expect(month.perDay, const Money.eur(12400));
    });

    test('follows the total budget when there is one', () {
      final month = timeline(budget: 50000);
      expect(month.hasBudget, isTrue);
      expect(month.limit, const Money.eur(50000));
      expect(month.spentShare(month.todayIndex), 0.8);
      expect(month.status, BudgetStatus.ahead);
      expect(month.perDay, const Money.eur(2000));
      expect(timeline(budget: 30000).status, BudgetStatus.over);
      expect(timeline(budget: 30000).perDay, const Money.eur(0));
    });

    test('leaves out a budget in another currency than the balance', () {
      final month = MonthTimeline.build(
        header: header(),
        startsOn: DateTime(2026, 12),
        endsOn: DateTime(2026, 12, 10),
        today: DateTime(2026, 12, 6),
        spent: const Money.eur(40000),
        budget: Money(50000, Currency('CHF')),
      );
      expect(month.hasBudget, isFalse);
      expect(month.limit, const Money.eur(102000));
    });

    test('tells whether the budget sets the pace', () {
      // 100 € left in the budget, 620 € available.
      expect(timeline(budget: 50000).budgetSetsPace, isTrue);
      // The budget allows more than what is available.
      expect(timeline(budget: 200000).budgetSetsPace, isFalse);
      expect(timeline(budget: 200000).perDay, const Money.eur(12400));
      expect(timeline().budgetSetsPace, isFalse);
      expect(
        timeline(balance: header(available: -1), budget: 30000).budgetSetsPace,
        isFalse,
      );
    });

    test('warns when nothing is available any more', () {
      final month = timeline(balance: header(available: -1000), spent: 0);
      expect(month.limit, const Money.eur(0));
      expect(month.status, BudgetStatus.over);
      expect(month.spentShare(month.todayIndex), 0);
      expect(timeline(budget: 0, spent: 100).spentShare(0), greaterThan(1));
    });
  });

  group('UpcomingItem', () {
    Provision provision(String id, DateTime? dueOn) => Provision(
      id: id,
      name: id,
      amount: const Money.eur(24000),
      dueDates: const [],
      share: const Money.eur(2000),
      reserved: const Money.eur(10000),
      upcoming: dueOn == null
          ? null
          : UpcomingOccurrence(
              dueOn: dueOn,
              monthsLeft: 1,
              reserved: const Money.eur(10000),
            ),
    );

    test('lists what is due, soonest first', () {
      final items = UpcomingItem.list(
        series: [
          series(20, -1000),
          series(18, 500),
          series(18, -500),
          series(17, -1000, expected: false),
        ],
        provisions: [
          provision('car', DateTime(2027, 1, 12)),
          provision('far', DateTime(2027, 6, 12)),
          provision('paid', null),
        ],
        today: DateTime(2026, 12, 16),
      );
      expect(
        [for (final item in items) (item.dueOn, item.amount.cents)],
        [
          (DateTime(2026, 12, 18), -500),
          (DateTime(2026, 12, 18), 500),
          (DateTime(2026, 12, 20), -1000),
          (DateTime(2027, 1, 12), -24000),
        ],
      );
      expect((items.first as UpcomingSeries).series.signature, 'S18');
      expect((items.last as UpcomingProvision).provision.id, 'car');
    });
  });
}
