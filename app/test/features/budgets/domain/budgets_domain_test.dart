import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/budgets/domain/usecases/budget_changes.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

class _MockBudgets extends Mock implements BudgetsRepository;

class _MockSpaces extends Mock implements SpacesRepository;

BudgetProgress _progress({
  int spent = 0,
  int available = 1000,
  String? categoryId = 'c1',
  String id = 'b1',
}) => BudgetProgress(
  budgetId: id,
  categoryId: categoryId,
  amount: const Money.eur(1000),
  carried: Money.eur(available - 1000),
  available: Money.eur(available),
  spent: Money.eur(spent),
  rollover: true,
);

void main() {
  group('BudgetMonth', () {
    test('rejects a month out of range', () {
      expect(() => BudgetMonth(2026, 0), throwsArgumentError);
      expect(() => BudgetMonth(2026, 13), throwsArgumentError);
    });

    test('finds the month holding a day', () {
      expect(
        BudgetMonth.containing(DateTime(2026, 12, 17), startDay: 1),
        BudgetMonth(2026, 12),
      );
      expect(
        BudgetMonth.containing(DateTime(2026, 12, 24), startDay: 25),
        BudgetMonth(2026, 11),
      );
      expect(
        BudgetMonth.containing(DateTime(2026, 12, 25), startDay: 25),
        BudgetMonth(2026, 12),
      );
      expect(
        BudgetMonth.containing(DateTime(2027, 1, 3), startDay: 25),
        BudgetMonth(2026, 12),
      );
    });

    test('clamps the start day to short months', () {
      expect(
        BudgetMonth.containing(DateTime(2027, 2, 28), startDay: 31),
        BudgetMonth(2027, 2),
      );
      expect(
        BudgetMonth.containing(DateTime(2027, 3), startDay: 31),
        BudgetMonth(2027, 2),
      );
    });

    test('moves across years', () {
      expect(BudgetMonth(2026, 12).next, BudgetMonth(2027, 1));
      expect(BudgetMonth(2027, 1).previous, BudgetMonth(2026, 12));
      expect(BudgetMonth(2026, 5).next, BudgetMonth(2026, 6));
      expect(BudgetMonth(2026, 5).previous, BudgetMonth(2026, 4));
    });

    test('has a key, an order and value semantics', () {
      expect(BudgetMonth(2026, 12).key, DateTime(2026, 12));
      expect(BudgetMonth(2026, 12).compareTo(BudgetMonth(2027, 1)), isNegative);
      expect(BudgetMonth(2027, 1).compareTo(BudgetMonth(2026, 12)), isPositive);
      expect(BudgetMonth(2027, 1).compareTo(BudgetMonth(2027, 1)), 0);
      expect(BudgetMonth(2027, 1).monthsAfter(BudgetMonth(2025, 11)), 14);
      expect(BudgetMonth(2025, 11).monthsAfter(BudgetMonth(2027, 1)), -14);
      expect(BudgetMonth(2026, 12), isNot(BudgetMonth(2026, 11)));
      expect(BudgetMonth(2026, 12).hashCode, BudgetMonth(2026, 12).hashCode);
      expect(BudgetMonth(2026, 12).toString(), 'BudgetMonth(2026-12)');
    });
  });

  group('BudgetProgress', () {
    final startsOn = DateTime(2026, 12);
    final endsOn = DateTime(2026, 12, 31);

    BudgetStatus status(BudgetProgress progress, DateTime today) =>
        progress.status(today: today, startsOn: startsOn, endsOn: endsOn);

    test('derives the remainder and the share spent', () {
      final progress = _progress(spent: 250);
      expect(progress.isTotal, isFalse);
      expect(_progress(categoryId: null).isTotal, isTrue);
      expect(progress.remaining, const Money.eur(750));
      expect(progress.spentShare, 0.25);
      expect(_progress(spent: 10, available: 0).spentShare, 0);
      expect(_progress(spent: 10, available: -5).spentShare, 0);
    });

    test('compares spending with the share of the month elapsed', () {
      // 31 days: on the 10th, 10/31 of the month has elapsed.
      expect(
        status(_progress(spent: 300), DateTime(2026, 12, 10)),
        BudgetStatus.onTrack,
      );
      expect(
        status(_progress(spent: 400), DateTime(2026, 12, 10)),
        BudgetStatus.ahead,
      );
      expect(
        status(_progress(spent: 1001), DateTime(2026, 12, 31)),
        BudgetStatus.over,
      );
      expect(
        status(_progress(spent: 1000), DateTime(2027, 1, 5)),
        BudgetStatus.onTrack,
      );
      expect(
        status(_progress(spent: 1), DateTime(2026, 11, 30)),
        BudgetStatus.ahead,
      );
      expect(status(_progress(), DateTime(2026, 11, 30)), BudgetStatus.onTrack);
    });

    test('has value semantics', () {
      expect(_progress(), _progress());
      expect(_progress(), isNot(_progress(spent: 1)));
      expect(_progress().hashCode, _progress().hashCode);
      expect(_progress().toString(), contains('b1'));
    });
  });

  group('SavingsGoalProgress', () {
    SavingsGoalProgress goal({int saved = 100, int target = 400}) =>
        SavingsGoalProgress(
          goalId: 'g1',
          kind: SavingsGoalKind.project,
          name: 'Trip',
          target: Money.eur(target),
          saved: Money.eur(saved),
          dueOn: DateTime(2027, 8),
          accountId: 'a1',
          monthsLeft: 3,
          monthlyEffort: const Money.eur(100),
        );

    test('derives its progress', () {
      expect(goal().isProject, isTrue);
      expect(goal().reached, isFalse);
      expect(goal(saved: 400).reached, isTrue);
      expect(goal().savedShare, 0.25);
      expect(goal(saved: -5).savedShare, 0);
      expect(
        const SavingsGoalProgress(
          goalId: 'g2',
          kind: SavingsGoalKind.monthly,
          target: Money.eur(1),
          saved: Money.eur(0),
        ).isProject,
        isFalse,
      );
    });

    test('has value semantics', () {
      expect(goal(), goal());
      expect(goal(), isNot(goal(saved: 1)));
      expect(goal().hashCode, goal().hashCode);
      expect(goal().toString(), contains('g1'));
    });
  });

  group('MonthSummary', () {
    const summary = MonthSummary(
      income: Money.eur(3),
      spent: Money.eur(2),
      saved: Money.eur(1),
    );

    test('has a currency and value semantics', () {
      expect(summary.currency, Currency.eur);
      expect(
        summary,
        const MonthSummary(
          income: Money.eur(3),
          spent: Money.eur(2),
          saved: Money.eur(1),
        ),
      );
      expect(
        summary,
        isNot(
          const MonthSummary(
            income: Money.eur(3),
            spent: Money.eur(2),
            saved: Money.eur(0),
          ),
        ),
      );
      expect(summary.hashCode, summary.hashCode);
      expect(summary.toString(), contains('MonthSummary'));
    });
  });

  group('BudgetOverview', () {
    test('sorts budgets and goals for the home screen', () {
      final total = _progress(categoryId: null);
      final category = _progress();
      const monthly = SavingsGoalProgress(
        goalId: 'm',
        kind: SavingsGoalKind.monthly,
        target: Money.eur(1),
        saved: Money.eur(0),
      );
      const project = SavingsGoalProgress(
        goalId: 'p',
        kind: SavingsGoalKind.project,
        target: Money.eur(1),
        saved: Money.eur(0),
      );
      final overview = BudgetOverview(
        spaceId: 's1',
        month: BudgetMonth(2026, 12),
        startsOn: DateTime(2026, 12),
        endsOn: DateTime(2026, 12, 31),
        budgets: [category, total],
        goals: const [project, monthly],
      );
      expect(overview.totalBudget, total);
      expect(overview.categoryBudgets, [category]);
      expect(overview.monthlyGoal, monthly);
      expect(overview.projects, [project]);
      expect(overview.hasNoTargets, isFalse);

      final empty = BudgetOverview(
        spaceId: 's1',
        month: BudgetMonth(2026, 12),
        startsOn: DateTime(2026, 12),
        endsOn: DateTime(2026, 12, 31),
      );
      expect(empty.totalBudget, isNull);
      expect(empty.monthlyGoal, isNull);
      expect(empty.hasNoTargets, isTrue);
    });

    test('puts the budgets that need attention first', () {
      final overview = BudgetOverview(
        spaceId: 's1',
        month: BudgetMonth(2026, 12),
        startsOn: DateTime(2026, 12),
        endsOn: DateTime(2026, 12, 31),
        budgets: [
          _progress(id: 'calm', spent: 100),
          _progress(id: 'same2', spent: 200),
          _progress(id: 'over', spent: 1001),
          _progress(id: 'total', spent: 5000, categoryId: null),
          _progress(id: 'same1', spent: 200),
          _progress(id: 'ahead', spent: 900),
        ],
      );
      expect(
        [
          for (final budget in overview.byRisk(DateTime(2026, 12, 10)))
            budget.budgetId,
        ],
        ['over', 'ahead', 'same1', 'same2', 'calm'],
      );
      expect(
        [
          for (final budget in overview.toWatch(DateTime(2026, 12, 10)))
            budget.budgetId,
        ],
        ['over', 'ahead'],
      );
    });

    test('knows what was spent in each currency', () {
      MonthSummary summary(Money spent) => MonthSummary(
        income: Money.zero(spent.currency),
        spent: spent,
        saved: Money.zero(spent.currency),
      );
      final francs = Currency('CHF');
      final overview = BudgetOverview(
        spaceId: 's1',
        month: BudgetMonth(2026, 12),
        startsOn: DateTime(2026, 12),
        endsOn: DateTime(2026, 12, 31),
        summaries: [
          summary(const Money.eur(1200)),
          summary(Money(500, francs)),
        ],
      );
      expect(overview.spentIn(Currency.eur), const Money.eur(1200));
      expect(overview.spentIn(francs), Money(500, francs));
      expect(overview.spentIn(Currency('USD')).isZero, isTrue);
      // One line per currency, the main one first; nothing is added.
      expect(overview.currencies(Currency.eur), [Currency.eur, francs]);
      expect(overview.currencies(francs), [francs, Currency.eur]);
      expect(overview.summaryIn(francs)?.spent, Money(500, francs));
      expect(overview.summaryIn(Currency('USD')), isNull);
      expect(overview.uncounted, isEmpty);
    });
  });

  group('BudgetChanges', () {
    late _MockBudgets budgets;
    late _MockSpaces spaces;
    late BudgetChanges changes;
    final month = BudgetMonth(2026, 12);

    setUpAll(() {
      registerFallbackValue(const Money.eur(0));
      registerFallbackValue(BudgetMonth(2026, 1));
      registerFallbackValue(DateTime(2026));
    });

    setUp(() {
      budgets = _MockBudgets();
      spaces = _MockSpaces();
      changes = BudgetChanges(budgets, spaces);
      when(() => budgets.refresh(any(), any()))
          .thenAnswer((_) async => const Ok(null));
    });

    test('sets a budget, then refreshes the month', () async {
      when(
        () => budgets.setBudget(
          spaceId: any(named: 'spaceId'),
          categoryId: any(named: 'categoryId'),
          amount: any(named: 'amount'),
          rollover: any(named: 'rollover'),
        ),
      ).thenAnswer((_) async => const Ok(null));

      final result = await changes.setBudget(
        spaceId: 's1',
        month: month,
        categoryId: 'c1',
        amount: const Money.eur(40000),
        rollover: true,
      );

      expect(result.isOk, isTrue);
      verify(
        () => budgets.setBudget(
          spaceId: 's1',
          categoryId: 'c1',
          amount: const Money.eur(40000),
          rollover: true,
        ),
      ).called(1);
      verify(() => budgets.refresh('s1', month)).called(1);
    });

    test('refuses an amount that is not positive', () async {
      expect(
        (await changes.setBudget(
          spaceId: 's1',
          month: month,
          categoryId: null,
          amount: const Money.eur(0),
          rollover: false,
        )).failureOrNull,
        isA<InvalidInputFailure>(),
      );
      expect(
        (await changes.setMonthlySavingsGoal(
          spaceId: 's1',
          month: month,
          target: const Money.eur(-1),
        )).failureOrNull,
        isA<InvalidInputFailure>(),
      );
      verifyNever(() => budgets.refresh(any(), any()));
    });

    test('does not refresh after a failed change', () async {
      when(() => budgets.deleteBudget('b1'))
          .thenAnswer((_) async => const Err(NetworkFailure()));

      final result = await changes.deleteBudget(
        spaceId: 's1',
        month: month,
        budgetId: 'b1',
      );

      expect(result.failureOrNull, isA<NetworkFailure>());
      verifyNever(() => budgets.refresh(any(), any()));
    });

    test('sets the monthly savings goal', () async {
      when(() => budgets.setMonthlySavingsGoal('s1', const Money.eur(80000)))
          .thenAnswer((_) async => const Ok(null));

      final result = await changes.setMonthlySavingsGoal(
        spaceId: 's1',
        month: month,
        target: const Money.eur(80000),
      );

      expect(result.isOk, isTrue);
      verify(() => budgets.refresh('s1', month)).called(1);
    });

    test('saves a project with a trimmed name and a plain date', () async {
      when(
        () => budgets.saveProject(
          spaceId: any(named: 'spaceId'),
          name: any(named: 'name'),
          target: any(named: 'target'),
          dueOn: any(named: 'dueOn'),
          accountId: any(named: 'accountId'),
          saved: any(named: 'saved'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer((_) async => const Ok(null));

      final result = await changes.saveProject(
        spaceId: 's1',
        month: month,
        name: '  Trip ',
        target: const Money.eur(300000),
        dueOn: DateTime(2027, 8, 15, 13, 30),
        accountId: 'a1',
        saved: const Money.eur(0),
        projectId: 'p1',
      );

      expect(result.isOk, isTrue);
      verify(
        () => budgets.saveProject(
          spaceId: 's1',
          name: 'Trip',
          target: const Money.eur(300000),
          dueOn: DateTime(2027, 8, 15),
          accountId: 'a1',
          saved: const Money.eur(0),
          projectId: 'p1',
        ),
      ).called(1);
    });

    test('refuses an invalid project', () async {
      Future<Failure?> save({
        String name = 'Trip',
        int target = 100,
        int saved = 0,
      }) async => (await changes.saveProject(
        spaceId: 's1',
        month: month,
        name: name,
        target: Money.eur(target),
        dueOn: DateTime(2027),
        accountId: null,
        saved: Money.eur(saved),
      )).failureOrNull;

      expect(await save(name: '  '), isA<InvalidInputFailure>());
      expect(await save(name: 'x' * 51), isA<InvalidInputFailure>());
      expect(await save(target: 0), isA<InvalidInputFailure>());
      expect(await save(saved: -1), isA<InvalidInputFailure>());
    });

    test('deletes a goal', () async {
      when(() => budgets.deleteSavingsGoal('g1'))
          .thenAnswer((_) async => const Ok(null));

      final result = await changes.deleteSavingsGoal(
        spaceId: 's1',
        month: month,
        goalId: 'g1',
      );

      expect(result.isOk, isTrue);
      verify(() => budgets.refresh('s1', month)).called(1);
    });

    test('changes the start day, then refreshes the spaces', () async {
      when(() => budgets.setMonthStartDay('s1', 25))
          .thenAnswer((_) async => const Ok(null));
      when(spaces.refresh).thenAnswer((_) async => const Ok(null));

      expect((await changes.setMonthStartDay('s1', 25)).isOk, isTrue);
      verify(spaces.refresh).called(1);
    });

    test('refuses a start day out of range or failing', () async {
      expect(
        (await changes.setMonthStartDay('s1', 0)).failureOrNull,
        isA<InvalidInputFailure>(),
      );
      expect(
        (await changes.setMonthStartDay('s1', 32)).failureOrNull,
        isA<InvalidInputFailure>(),
      );
      when(() => budgets.setMonthStartDay('s1', 5))
          .thenAnswer((_) async => const Err(UnauthorizedFailure()));
      expect(
        (await changes.setMonthStartDay('s1', 5)).failureOrNull,
        isA<UnauthorizedFailure>(),
      );
      verifyNever(spaces.refresh);
    });
  });
}
