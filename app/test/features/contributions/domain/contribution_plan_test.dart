import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';

ContributionPlan _plan({required int dueDay}) => ContributionPlan(
  mode: ContributionMode.equal,
  need: const Money.eur(100000),
  computed: const Money.eur(100000),
  dueDay: dueDay,
  shares: const {},
);

void main() {
  group('ContributionPlan.fromState', () {
    test('reads what the server describes', () {
      final plan = ContributionPlan.fromState(const {
        'mode': 'income_ratio',
        'need_cents': 100000,
        'computed_cents': 98000,
        'currency': 'EUR',
        'due_day': 5,
        'shares': <String, Object?>{'camille': 60000, 'alex': 40000},
      })!;

      expect(plan.mode, ContributionMode.incomeRatio);
      expect(plan.need, const Money.eur(100000));
      expect(plan.computed, const Money.eur(98000));
      expect(plan.dueDay, 5);
      expect(plan.shares, const {
        'camille': Money.eur(60000),
        'alex': Money.eur(40000),
      });
    });

    test('is nothing once nothing is asked', () {
      expect(ContributionPlan.fromState(const {'deleted': true}), isNull);
      expect(ContributionPlan.fromState(const {'mode': null}), isNull);
    });
  });

  // The same examples as in contributions.test.sql.
  group('contributionDueOn', () {
    for (final (month, startDay, dueDay, expected) in [
      (BudgetMonth(2026, 12), 1, 5, DateTime(2026, 12, 5)),
      (BudgetMonth(2026, 12), 25, 28, DateTime(2026, 12, 28)),
      (BudgetMonth(2026, 12), 25, 3, DateTime(2027, 1, 3)),
      (BudgetMonth(2027, 2), 1, 31, DateTime(2027, 2, 28)),
      (BudgetMonth(2027, 1), 30, 29, DateTime(2027, 2, 27)),
    ]) {
      test('the $dueDay of $month, that starts on $startDay', () {
        expect(
          contributionDueOn(month, startDay: startDay, dueDay: dueDay),
          expected,
        );
      });
    }
  });

  group('firstContributionMonth', () {
    final december = BudgetMonth(2026, 12);
    final january = BudgetMonth(2027, 1);

    test('is this month while the transfers are still to come', () {
      BudgetMonth first(int day) => firstContributionMonth(
        today: DateTime(2026, 12, day, 18, 30),
        startDay: 1,
        dueDay: 5,
      );

      expect(first(5), december);
      expect(first(6), january);
    });

    test('leaves alone a month whose transfers already came', () {
      BudgetMonth first(int day) => firstContributionMonth(
        today: DateTime(2026, 12, day),
        startDay: 1,
        dueDay: 28,
        inForce: _plan(dueDay: 10),
      );

      expect(first(10), december);
      expect(first(11), january);
    });
  });
}
