import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';

/// The next occurrence of a provision not paid yet.
@immutable
final class UpcomingOccurrence {
  /// Creates the occurrence.
  const new({
    required this.dueOn,
    required this.monthsLeft,
    required this.reserved,
  });

  /// Its due date.
  final DateTime dueOn;

  /// The budget months left before it, the current one included (0 once
  /// the due date has passed).
  final int monthsLeft;

  /// What is set aside for it so far.
  final Money reserved;
}

/// The latest occurrence of a provision paid by a real transaction.
@immutable
final class PaidOccurrence {
  /// Creates the occurrence.
  const new({
    required this.dueOn,
    required this.transactionId,
    required this.paid,
    required this.shortfall,
  });

  /// Its due date.
  final DateTime dueOn;

  /// The transaction that paid it.
  final String transactionId;

  /// What it cost.
  final Money paid;

  /// What was missing from the reserve when it was paid.
  final Money shortfall;
}

/// A yearly expense turned into a monthly charge, with its state in a
/// budget month, computed by the server (`public.provision_progress`).
@immutable
final class Provision {
  /// Creates a provision.
  const new({
    required this.id,
    required this.name,
    required this.amount,
    required this.dueDates,
    required this.share,
    required this.reserved,
    this.categoryId,
    this.matchPattern,
    this.tolerancePercent = defaultTolerancePercent,
    this.upcoming,
    this.lastPaid,
  });

  /// The tolerance proposed for a new provision.
  static const defaultTolerancePercent = 10;

  /// The provision id.
  final String id;

  /// Its name.
  final String name;

  /// The amount of each occurrence.
  final Money amount;

  /// Its due dates, every year, in calendar order.
  final List<DueDate> dueDates;

  /// The category its shares count in.
  final String? categoryId;

  /// A label fragment that links a transaction automatically.
  final String? matchPattern;

  /// How far (in percent of [amount]) a linked transaction can be.
  final int tolerancePercent;

  /// What it sets aside this month.
  final Money share;

  /// What is set aside and not spent yet.
  final Money reserved;

  /// The next occurrence not paid yet.
  final UpcomingOccurrence? upcoming;

  /// The latest paid occurrence.
  final PaidOccurrence? lastPaid;

  /// What the latest payment cost beyond (or, when negative, below) the
  /// amount; `null` when nothing was paid or it cost the amount exactly.
  Money? get lastDifference {
    final paid = lastPaid;
    if (paid == null || paid.paid == amount) return null;
    return paid.paid - amount;
  }
}
