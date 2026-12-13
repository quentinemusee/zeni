import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// The two kinds of savings goals.
enum SavingsGoalKind {
  /// An amount to put aside every month.
  monthly,

  /// A target amount by a date.
  project,
}

/// A savings goal and its progress in a budget month, computed by the
/// server (`public.savings_goal_progress`).
@immutable
final class SavingsGoalProgress {
  /// Creates the progress of a goal.
  const new({
    required this.goalId,
    required this.kind,
    required this.target,
    required this.saved,
    this.name,
    this.dueOn,
    this.accountId,
    this.monthsLeft,
    this.monthlyEffort,
  });

  /// The goal id.
  final String goalId;

  /// Monthly goal or project.
  final SavingsGoalKind kind;

  /// The name of a project.
  final String? name;

  /// The amount to reach.
  final Money target;

  /// What is put aside: the month's savings for the monthly goal; the
  /// linked account's balance, or the amount entered, for a project.
  final Money saved;

  /// The date a project's target is needed by.
  final DateTime? dueOn;

  /// The savings account a project follows.
  final String? accountId;

  /// The budget months left before a project's date, the current one
  /// included (0 once the date has passed).
  final int? monthsLeft;

  /// What a project still needs each month.
  final Money? monthlyEffort;

  /// Whether this is a project.
  bool get isProject => kind == SavingsGoalKind.project;

  /// Whether the target is reached.
  bool get reached => saved.cents >= target.cents;

  /// The share of the target put aside, for display.
  double get savedShare => saved.cents <= 0 ? 0 : saved.cents / target.cents;

  @override
  bool operator ==(Object other) =>
      other is SavingsGoalProgress &&
      other.goalId == goalId &&
      other.kind == kind &&
      other.name == name &&
      other.target == target &&
      other.saved == saved &&
      other.dueOn == dueOn &&
      other.accountId == accountId &&
      other.monthsLeft == monthsLeft &&
      other.monthlyEffort == monthlyEffort;

  @override
  int get hashCode => Object.hash(
    goalId,
    kind,
    name,
    target,
    saved,
    dueOn,
    accountId,
    monthsLeft,
    monthlyEffort,
  );

  @override
  String toString() => 'SavingsGoalProgress($goalId, $kind, $saved / $target)';
}
