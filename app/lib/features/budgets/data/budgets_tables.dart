import 'package:drift/drift.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';

/// Cached `public.budget_month_bounds` of the fetched months.
@DataClassName('BudgetMonthRow')
class BudgetMonthsTable extends Table {
  @override
  String get tableName => 'budget_months';

  TextColumn get spaceId => text()();

  /// The month key (first day of the calendar month it starts in).
  DateTimeColumn get month => dateTime()();
  DateTimeColumn get startsOn => dateTime()();
  DateTimeColumn get endsOn => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, month};
}

/// Cached `public.month_summary` rows.
@DataClassName('MonthSummaryRow')
class MonthSummariesTable extends Table {
  @override
  String get tableName => 'month_summaries';

  TextColumn get spaceId => text()();
  DateTimeColumn get month => dateTime()();
  TextColumn get currency => text()();
  IntColumn get incomeCents => integer()();
  IntColumn get spentCents => integer()();
  IntColumn get savedCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, month, currency};
}

/// Cached `public.budget_progress` rows.
@DataClassName('BudgetProgressRow')
class BudgetProgressTable extends Table {
  @override
  String get tableName => 'budget_progress';

  TextColumn get spaceId => text()();
  DateTimeColumn get month => dateTime()();
  TextColumn get budgetId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get currency => text()();
  IntColumn get amountCents => integer()();
  BoolColumn get rollover => boolean()();
  IntColumn get carriedCents => integer()();
  IntColumn get availableCents => integer()();
  IntColumn get spentCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, month, budgetId};
}

/// Cached `public.savings_goal_progress` rows.
@DataClassName('SavingsGoalProgressRow')
class SavingsGoalProgressTable extends Table {
  @override
  String get tableName => 'savings_goal_progress';

  TextColumn get spaceId => text()();
  DateTimeColumn get month => dateTime()();
  TextColumn get goalId => text()();
  TextColumn get kind => textEnum<SavingsGoalKind>()();
  TextColumn get name => text().nullable()();
  TextColumn get currency => text()();
  IntColumn get targetCents => integer()();
  DateTimeColumn get dueOn => dateTime().nullable()();
  TextColumn get accountId => text().nullable()();
  IntColumn get savedCents => integer()();
  IntColumn get monthsLeft => integer().nullable()();
  IntColumn get monthlyEffortCents => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, month, goalId};
}

/// Cached `public.uncounted_spending` rows: what a budget month spent in
/// another currency than the main one of the space.
@DataClassName('UncountedSpendingRow')
class UncountedSpendingTable extends Table {
  @override
  String get tableName => 'uncounted_spending';

  TextColumn get spaceId => text()();
  DateTimeColumn get month => dateTime()();
  TextColumn get currency => text()();
  IntColumn get spentCents => integer()();

  @override
  Set<Column<Object>> get primaryKey => {spaceId, month, currency};
}
