import 'package:meta/meta.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';

/// Everything the home screen shows about a budget month of a space.
@immutable
final class BudgetOverview {
  /// Creates an overview.
  const new({
    required this.spaceId,
    required this.month,
    required this.startsOn,
    required this.endsOn,
    this.summaries = const [],
    this.budgets = const [],
    this.goals = const [],
    this.uncounted = const [],
  });

  /// The space.
  final String spaceId;

  /// The budget month.
  final BudgetMonth month;

  /// Its first day.
  final DateTime startsOn;

  /// Its last day.
  final DateTime endsOn;

  /// Income, spending and savings, one per currency.
  final List<MonthSummary> summaries;

  /// The budgets active this month.
  final List<BudgetProgress> budgets;

  /// The monthly savings goal and the projects.
  final List<SavingsGoalProgress> goals;

  /// What the month spent in each currency other than the main one of the
  /// space, by code: no budget counts it.
  final List<Money> uncounted;

  /// The currencies the month has figures in, [main] first when it is one of
  /// them, then by code.
  List<Currency> currencies(Currency main) =>
      mainFirst(summaries.map((summary) => summary.currency), main);

  /// The figures of the month in [currency], `null` when it has none.
  MonthSummary? summaryIn(Currency currency) =>
      summaries.where((summary) => summary.currency == currency).firstOrNull;

  /// The budget of the month's total spending, if any.
  BudgetProgress? get totalBudget =>
      budgets.where((budget) => budget.isTotal).firstOrNull;

  /// The budgets of categories.
  List<BudgetProgress> get categoryBudgets => [
    for (final budget in budgets)
      if (!budget.isTotal) budget,
  ];

  /// The budgets of categories, those that need attention first: over their
  /// limit, then ahead of the month, then the others, the fullest first.
  List<BudgetProgress> byRisk(DateTime today) {
    int risk(BudgetProgress budget) =>
        budget.status(today: today, startsOn: startsOn, endsOn: endsOn).index;
    return categoryBudgets..sort((a, b) {
      final byRisk = risk(b).compareTo(risk(a));
      if (byRisk != 0) return byRisk;
      final byShare = b.spentShare.compareTo(a.spentShare);
      return byShare != 0 ? byShare : a.budgetId.compareTo(b.budgetId);
    });
  }

  /// The budgets of categories that need attention, by [byRisk].
  List<BudgetProgress> toWatch(DateTime today) => [
    for (final budget in byRisk(today))
      if (budget.status(today: today, startsOn: startsOn, endsOn: endsOn) !=
          BudgetStatus.onTrack)
        budget,
  ];

  /// What was spent in [currency].
  Money spentIn(Currency currency) =>
      summaryIn(currency)?.spent ?? Money.zero(currency);

  /// The monthly savings goal, if any.
  SavingsGoalProgress? get monthlyGoal =>
      goals.where((goal) => !goal.isProject).firstOrNull;

  /// The projects, soonest first.
  List<SavingsGoalProgress> get projects => [
    for (final goal in goals)
      if (goal.isProject) goal,
  ];

  /// Whether there is no budget and no goal.
  bool get hasNoTargets => budgets.isEmpty && goals.isEmpty;
}
