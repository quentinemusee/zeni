import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';

/// Something the server noticed and tells the user.
@immutable
final class AppNotification {
  /// Creates a notification.
  const new({
    required this.id,
    required this.event,
    required this.createdAt,
    required this.isRead,
    this.spaceId,
  });

  /// The notification id.
  final String id;

  /// What happened.
  final NotificationEvent event;

  /// When it was noticed.
  final DateTime createdAt;

  /// Whether the user saw it.
  final bool isRead;

  /// The space it is about; null for a bank.
  final String? spaceId;
}

/// What a notification can tell.
@immutable
sealed class NotificationEvent {
  /// Creates an event.
  const new();
}

/// The spending of a month reached a threshold of its budget.
final class BudgetReached extends NotificationEvent {
  /// Creates the event.
  const new({
    required this.budgetId,
    required this.percent,
    required this.spent,
    required this.budgeted,
    required this.month,
    this.categoryId,
  });

  /// The budget.
  final String budgetId;

  /// The threshold reached, in percent of the budget.
  final int percent;

  /// What was spent.
  final Money spent;

  /// What could be spent, carried over from the previous month included;
  /// not positive when nothing was left from the start.
  final Money budgeted;

  /// The month.
  final BudgetMonth month;

  /// The category of the budget; null when it limits all spending.
  final String? categoryId;

  /// Whether more was spent than planned.
  bool get isOver => spent.compareTo(budgeted) > 0;
}

/// The access to a bank ends soon.
final class BankExpiring extends NotificationEvent {
  /// Creates the event.
  const new({
    required this.connectionId,
    required this.institutionName,
    required this.expiresAt,
  });

  /// The bank connection.
  final String connectionId;

  /// The name of the bank.
  final String institutionName;

  /// When the access ends.
  final DateTime expiresAt;
}

/// A member of a shared space changed it, or suggests to.
final class SpaceChange extends NotificationEvent {
  /// Creates the event.
  const new({
    required this.requestId,
    required this.kind,
    required this.isApplied,
    this.authorName,
  });

  /// The request that made the change.
  final String requestId;

  /// What it changes.
  final SpaceRequestKind kind;

  /// Whether the change was made; else it waits for the user's answer.
  final bool isApplied;

  /// Who is behind it; null for someone who left.
  final String? authorName;
}

/// An expense over the limit the user chose.
final class LargeExpense extends NotificationEvent {
  /// Creates the event.
  const new({
    required this.transactionId,
    required this.label,
    required this.amount,
    required this.bookedOn,
  });

  /// The transaction.
  final String transactionId;

  /// Who was paid, as the bank says it.
  final String label;

  /// The amount, negative.
  final Money amount;

  /// The day it was paid.
  final DateTime bookedOn;
}

/// An expense started to come back every month.
final class NewSubscription extends NotificationEvent {
  /// Creates the event.
  const new({
    required this.transactionId,
    required this.label,
    required this.amount,
  });

  /// Its latest payment.
  final String transactionId;

  /// Who is paid, as the bank says it.
  final String label;

  /// The amount of each month, negative.
  final Money amount;
}

/// What the user pays each month to a joint account did not arrive.
final class ContributionMissing extends NotificationEvent {
  /// Creates the event.
  const new({
    required this.dueOn,
    required this.expected,
    required this.received,
  });

  /// The day it was expected.
  final DateTime dueOn;

  /// Their part of the month.
  final Money expected;

  /// What arrived of it.
  final Money received;
}

/// A budget month is over in a space. How it went is not part of it: the app
/// knows it better, whatever was sorted since.
final class MonthEnded extends NotificationEvent {
  /// Creates the event.
  const new({required this.month});

  /// The month.
  final BudgetMonth month;
}
