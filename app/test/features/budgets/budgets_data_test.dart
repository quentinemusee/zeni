import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/budgets/data/budgets_dtos.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/budgets/data/drift_budgets_repository.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';

class _MockRemote extends Mock implements BudgetsRemoteDataSource;

void main() {
  late AppDatabase database;
  late _MockRemote remote;
  late DriftBudgetsRepository repository;
  final month = BudgetMonth(2026, 12);
  final key = DateTime(2026, 12);

  setUpAll(() => registerFallbackValue(DateTime(2026)));

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    remote = _MockRemote();
    repository = DriftBudgetsRepository(database, remote);
  });
  tearDown(() => database.close());

  void serverReturns({bool visible = true}) {
    when(() => remote.fetchBounds('s1', key)).thenAnswer(
      (_) async => visible
          ? BudgetMonthBoundsDto.fromJson(const {
              'starts_on': '2026-12-01',
              'ends_on': '2026-12-31',
            })
          : null,
    );
    when(() => remote.fetchSummaries('s1', key)).thenAnswer(
      (_) async => [
        MonthSummaryDto.fromJson(const {
          'currency': 'EUR',
          'income_cents': 251000,
          'spent_cents': 7000,
          'saved_cents': 15000,
        }),
      ],
    );
    when(() => remote.fetchBudgets('s1', key)).thenAnswer(
      (_) async => [
        BudgetProgressDto.fromJson(const {
          'budget_id': 'b1',
          'category_id': 'c1',
          'currency': 'EUR',
          'amount_cents': 6000,
          'rollover': true,
          'carried_cents': 2000,
          'available_cents': 8000,
          'spent_cents': 3500,
        }),
      ],
    );
    when(() => remote.fetchUncounted('s1', key))
        .thenAnswer((_) async => [(currency: 'CHF', spentCents: 12000)]);
    when(() => remote.fetchGoals('s1', key)).thenAnswer(
      (_) async => [
        SavingsGoalProgressDto.fromJson(const {
          'goal_id': 'g1',
          'kind': 'project',
          'name': 'Trip',
          'currency': 'EUR',
          'target_cents': 300000,
          'due_on': '2027-05-10',
          'account_id': 'a1',
          'saved_cents': 50000,
          'months_left': 6,
          'monthly_effort_cents': 41667,
        }),
        SavingsGoalProgressDto.fromJson(const {
          'goal_id': 'g2',
          'kind': 'monthly',
          'name': null,
          'currency': 'EUR',
          'target_cents': 12000,
          'due_on': null,
          'account_id': null,
          'saved_cents': 15000,
          'months_left': null,
          'monthly_effort_cents': null,
        }),
      ],
    );
  }

  test('caches what the server computes and streams it', () async {
    expect(await repository.watchOverview('s1', month).first, isNull);
    serverReturns();

    expect((await repository.refresh('s1', month)).isOk, isTrue);
    final overview = (await repository.watchOverview('s1', month).first)!;

    expect(overview.month, month);
    expect(overview.uncounted, [Money(12000, Currency('CHF'))]);
    expect(overview.startsOn, DateTime(2026, 12));
    expect(overview.endsOn, DateTime(2026, 12, 31));
    expect(overview.summaries, const [
      MonthSummary(
        income: Money.eur(251000),
        spent: Money.eur(7000),
        saved: Money.eur(15000),
      ),
    ]);
    expect(overview.budgets, const [
      BudgetProgress(
        budgetId: 'b1',
        categoryId: 'c1',
        amount: Money.eur(6000),
        carried: Money.eur(2000),
        available: Money.eur(8000),
        spent: Money.eur(3500),
        rollover: true,
      ),
    ]);
    expect(overview.monthlyGoal?.saved, const Money.eur(15000));
    expect(
      overview.projects.single,
      SavingsGoalProgress(
        goalId: 'g1',
        kind: SavingsGoalKind.project,
        name: 'Trip',
        target: const Money.eur(300000),
        saved: const Money.eur(50000),
        dueOn: DateTime(2027, 5, 10),
        accountId: 'a1',
        monthsLeft: 6,
        monthlyEffort: const Money.eur(41667),
      ),
    );
    expect(
      await repository.watchOverview('s1', month.next).first,
      isNull,
      reason: 'each month is cached on its own',
    );
  });

  test('drops a month the server no longer shows', () async {
    serverReturns();
    await repository.refresh('s1', month);
    serverReturns(visible: false);

    await repository.refresh('s1', month);

    expect(await repository.watchOverview('s1', month).first, isNull);
  });

  test('turns server errors into failures', () async {
    when(() => remote.fetchBounds(any(), any())).thenThrow(Exception('boom'));
    when(() => remote.fetchSummaries(any(), any())).thenAnswer((_) async => []);
    when(() => remote.fetchBudgets(any(), any())).thenAnswer((_) async => []);
    when(() => remote.fetchGoals(any(), any())).thenAnswer((_) async => []);
    when(() => remote.fetchUncounted(any(), any())).thenAnswer((_) async => []);

    expect(
      (await repository.refresh('s1', month)).failureOrNull,
      isA<UnexpectedFailure>(),
    );
  });

  test('writes through the remote', () async {
    when(
      () => remote.setBudget(
        spaceId: 's1',
        categoryId: null,
        amountCents: 20000,
        rollover: false,
      ),
    ).thenAnswer((_) async {});
    when(() => remote.deleteBudget('b1')).thenAnswer((_) async {});
    when(() => remote.setMonthlySavingsGoal('s1', 12000))
        .thenAnswer((_) async {});
    when(
      () => remote.createProject(
        spaceId: 's1',
        name: 'Trip',
        targetCents: 300000,
        dueOn: DateTime(2027, 5, 10),
        accountId: null,
        savedCents: 100,
      ),
    ).thenAnswer((_) async {});
    when(
      () => remote.updateProject(
        projectId: 'g1',
        name: 'Trip',
        targetCents: 300000,
        dueOn: DateTime(2027, 5, 10),
        accountId: 'a1',
        savedCents: 0,
      ),
    ).thenAnswer((_) async {});
    when(() => remote.deleteSavingsGoal('g1')).thenAnswer((_) async {});
    when(() => remote.setMonthStartDay('s1', 25)).thenAnswer((_) async {});

    final results = [
      await repository.setBudget(
        spaceId: 's1',
        categoryId: null,
        amount: const Money.eur(20000),
        rollover: false,
      ),
      await repository.deleteBudget('b1'),
      await repository.setMonthlySavingsGoal('s1', const Money.eur(12000)),
      await repository.saveProject(
        spaceId: 's1',
        name: 'Trip',
        target: const Money.eur(300000),
        dueOn: DateTime(2027, 5, 10),
        accountId: null,
        saved: const Money.eur(100),
      ),
      await repository.saveProject(
        projectId: 'g1',
        spaceId: 's1',
        name: 'Trip',
        target: const Money.eur(300000),
        dueOn: DateTime(2027, 5, 10),
        accountId: 'a1',
        saved: const Money.eur(0),
      ),
      await repository.deleteSavingsGoal('g1'),
      await repository.setMonthStartDay('s1', 25),
    ];

    expect(results.every((result) => result.isOk), isTrue);
  });

  test('formats dates as the server expects', () {
    expect(
      BudgetsRemoteDataSource.formatDate(DateTime(2027, 5, 9, 23)),
      '2027-05-09',
    );
  });
}
