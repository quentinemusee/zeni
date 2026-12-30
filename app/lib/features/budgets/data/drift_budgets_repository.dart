import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';

/// [BudgetsRepository] backed by the drift cache and Supabase. Every amount
/// is computed by the server; the cache keeps each fetched month.
class DriftBudgetsRepository implements BudgetsRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final BudgetsRemoteDataSource _remote;

  @override
  Stream<BudgetOverview?> watchOverview(String spaceId, BudgetMonth month) =>
      _database
          .customSelect(
            'SELECT 1',
            readsFrom: {
              _database.budgetMonthsTable,
              _database.monthSummariesTable,
              _database.budgetProgressTable,
              _database.savingsGoalProgressTable,
              _database.uncountedSpendingTable,
            },
          )
          .watch()
          .asyncMap((_) => _load(spaceId, month));

  Future<BudgetOverview?> _load(String spaceId, BudgetMonth month) async {
    final key = month.key;
    final bounds =
        await (_database.select(_database.budgetMonthsTable)..where(
              (table) =>
                  table.spaceId.equals(spaceId) & table.month.equals(key),
            ))
            .getSingleOrNull();
    if (bounds == null) return null;
    final summaries =
        await (_database.select(_database.monthSummariesTable)
              ..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              )
              ..orderBy([(table) => OrderingTerm.asc(table.currency)]))
            .get();
    final budgets =
        await (_database.select(_database.budgetProgressTable)
              ..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              )
              ..orderBy([(table) => OrderingTerm.asc(table.budgetId)]))
            .get();
    final goals =
        await (_database.select(_database.savingsGoalProgressTable)
              ..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              )
              ..orderBy([
                (table) => OrderingTerm.asc(table.kind),
                (table) => OrderingTerm.asc(table.dueOn),
                (table) => OrderingTerm.asc(table.goalId),
              ]))
            .get();
    final uncounted =
        await (_database.select(_database.uncountedSpendingTable)
              ..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              )
              ..orderBy([(table) => OrderingTerm.asc(table.currency)]))
            .get();
    return BudgetOverview(
      spaceId: spaceId,
      month: month,
      startsOn: bounds.startsOn,
      endsOn: bounds.endsOn,
      summaries: [
        for (final row in summaries)
          MonthSummary(
            income: _money(row.incomeCents, row.currency),
            spent: _money(row.spentCents, row.currency),
            saved: _money(row.savedCents, row.currency),
          ),
      ],
      budgets: [
        for (final row in budgets)
          BudgetProgress(
            budgetId: row.budgetId,
            categoryId: row.categoryId,
            amount: _money(row.amountCents, row.currency),
            carried: _money(row.carriedCents, row.currency),
            available: _money(row.availableCents, row.currency),
            spent: _money(row.spentCents, row.currency),
            rollover: row.rollover,
          ),
      ],
      uncounted: [
        for (final row in uncounted) _money(row.spentCents, row.currency),
      ],
      goals: [
        for (final row in goals)
          SavingsGoalProgress(
            goalId: row.goalId,
            kind: row.kind,
            name: row.name,
            target: _money(row.targetCents, row.currency),
            saved: _money(row.savedCents, row.currency),
            dueOn: row.dueOn,
            accountId: row.accountId,
            monthsLeft: row.monthsLeft,
            monthlyEffort: row.monthlyEffortCents == null
                ? null
                : _money(row.monthlyEffortCents!, row.currency),
          ),
      ],
    );
  }

  static Money _money(int cents, String currency) =>
      Money(cents, Currency.fromCode(currency));

  @override
  Future<Result<void, Failure>> refresh(String spaceId, BudgetMonth month) =>
      guardRemote(() async {
        final key = month.key;
        final (bounds, summaries, budgets, goals, uncounted) = await (
          _remote.fetchBounds(spaceId, key),
          _remote.fetchSummaries(spaceId, key),
          _remote.fetchBudgets(spaceId, key),
          _remote.fetchGoals(spaceId, key),
          _remote.fetchUncounted(spaceId, key),
        ).wait;
        await _database.transaction(() async {
          await (_database.delete(_database.budgetMonthsTable)..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              ))
              .go();
          await (_database.delete(_database.monthSummariesTable)..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              ))
              .go();
          await (_database.delete(_database.budgetProgressTable)..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              ))
              .go();
          await (_database.delete(_database.savingsGoalProgressTable)..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              ))
              .go();
          await (_database.delete(_database.uncountedSpendingTable)..where(
                (table) =>
                    table.spaceId.equals(spaceId) & table.month.equals(key),
              ))
              .go();
          if (bounds == null) return;
          await _database.batch((batch) {
            batch
              ..insert(
                _database.budgetMonthsTable,
                BudgetMonthsTableCompanion.insert(
                  spaceId: spaceId,
                  month: key,
                  startsOn: bounds.startsOn,
                  endsOn: bounds.endsOn,
                ),
              )
              ..insertAll(_database.monthSummariesTable, [
                for (final dto in summaries)
                  MonthSummariesTableCompanion.insert(
                    spaceId: spaceId,
                    month: key,
                    currency: dto.currency,
                    incomeCents: dto.incomeCents,
                    spentCents: dto.spentCents,
                    savedCents: dto.savedCents,
                  ),
              ])
              ..insertAll(_database.uncountedSpendingTable, [
                for (final row in uncounted)
                  UncountedSpendingTableCompanion.insert(
                    spaceId: spaceId,
                    month: key,
                    currency: row.currency,
                    spentCents: row.spentCents,
                  ),
              ])
              ..insertAll(_database.budgetProgressTable, [
                for (final dto in budgets)
                  BudgetProgressTableCompanion.insert(
                    spaceId: spaceId,
                    month: key,
                    budgetId: dto.budgetId,
                    categoryId: Value(dto.categoryId),
                    currency: dto.currency,
                    amountCents: dto.amountCents,
                    rollover: dto.rollover,
                    carriedCents: dto.carriedCents,
                    availableCents: dto.availableCents,
                    spentCents: dto.spentCents,
                  ),
              ])
              ..insertAll(_database.savingsGoalProgressTable, [
                for (final dto in goals)
                  SavingsGoalProgressTableCompanion.insert(
                    spaceId: spaceId,
                    month: key,
                    goalId: dto.goalId,
                    kind: dto.kind,
                    name: Value(dto.name),
                    currency: dto.currency,
                    targetCents: dto.targetCents,
                    dueOn: Value(dto.dueOn),
                    accountId: Value(dto.accountId),
                    savedCents: dto.savedCents,
                    monthsLeft: Value(dto.monthsLeft),
                    monthlyEffortCents: Value(dto.monthlyEffortCents),
                  ),
              ]);
          });
        });
      });

  /// The key of the first of the [months] months that end with [until].
  static DateTime _firstKey(BudgetMonth until, int months) =>
      DateTime(until.year, until.month - (months - 1));

  @override
  Stream<Map<BudgetMonth, List<MonthSummary>>> watchSummaries(
    String spaceId, {
    required BudgetMonth until,
    required int months,
  }) =>
      (_database.select(_database.monthSummariesTable)
            ..where(
              (table) =>
                  table.spaceId.equals(spaceId) &
                  table.month.isBetweenValues(
                    _firstKey(until, months),
                    until.key,
                  ),
            )
            ..orderBy([
              (table) => OrderingTerm.asc(table.month),
              (table) => OrderingTerm.asc(table.currency),
            ]))
          .watch()
          .map((rows) {
            final byMonth = <BudgetMonth, List<MonthSummary>>{};
            for (final row in rows) {
              (byMonth[BudgetMonth(row.month.year, row.month.month)] ??= [])
                  .add(
                    MonthSummary(
                      income: _money(row.incomeCents, row.currency),
                      spent: _money(row.spentCents, row.currency),
                      saved: _money(row.savedCents, row.currency),
                    ),
                  );
            }
            return byMonth;
          });

  @override
  Future<Result<void, Failure>> refreshSummaries(
    String spaceId, {
    required BudgetMonth until,
    required int months,
  }) => guardRemote(() async {
    final summaries = await _remote.fetchSummariesUntil(
      spaceId,
      until.key,
      months: months,
    );
    await _database.transaction(() async {
      await (_database.delete(_database.monthSummariesTable)..where(
            (table) =>
                table.spaceId.equals(spaceId) &
                table.month.isBetweenValues(
                  _firstKey(until, months),
                  until.key,
                ),
          ))
          .go();
      await _database.batch((batch) {
        batch.insertAll(_database.monthSummariesTable, [
          for (final MapEntry(key: month, value: dtos) in summaries.entries)
            for (final dto in dtos)
              MonthSummariesTableCompanion.insert(
                spaceId: spaceId,
                month: month,
                currency: dto.currency,
                incomeCents: dto.incomeCents,
                spentCents: dto.spentCents,
                savedCents: dto.savedCents,
              ),
        ]);
      });
    });
  });

  @override
  Future<Result<void, Failure>> setBudget({
    required String spaceId,
    required String? categoryId,
    required Money amount,
    required bool rollover,
  }) => guardRemote(
    () => _remote.setBudget(
      spaceId: spaceId,
      categoryId: categoryId,
      amountCents: amount.cents,
      rollover: rollover,
    ),
  );

  @override
  Future<Result<void, Failure>> deleteBudget(String budgetId) =>
      guardRemote(() => _remote.deleteBudget(budgetId));

  @override
  Future<Result<void, Failure>> setMonthlySavingsGoal(
    String spaceId,
    Money target,
  ) => guardRemote(() => _remote.setMonthlySavingsGoal(spaceId, target.cents));

  @override
  Future<Result<void, Failure>> saveProject({
    required String spaceId,
    required String name,
    required Money target,
    required DateTime dueOn,
    required String? accountId,
    required Money saved,
    String? projectId,
  }) => guardRemote(
    () => projectId == null
        ? _remote.createProject(
            spaceId: spaceId,
            name: name,
            targetCents: target.cents,
            dueOn: dueOn,
            accountId: accountId,
            savedCents: saved.cents,
          )
        : _remote.updateProject(
            projectId: projectId,
            name: name,
            targetCents: target.cents,
            dueOn: dueOn,
            accountId: accountId,
            savedCents: saved.cents,
          ),
  );

  @override
  Future<Result<void, Failure>> deleteSavingsGoal(String goalId) =>
      guardRemote(() => _remote.deleteSavingsGoal(goalId));

  @override
  Future<Result<void, Failure>> setMonthStartDay(String spaceId, int day) =>
      guardRemote(() => _remote.setMonthStartDay(spaceId, day));
}
