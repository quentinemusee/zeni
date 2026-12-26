import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The money that came in and went out in a list of transactions.
///
/// It sums what the list shows; what counts in a budget is computed by the
/// server.
@immutable
final class MoneyFlow {
  /// Creates a flow.
  const new({required this.incoming, required this.outgoing});

  /// Sums the euro [transactions]; transfers between two accounts of the
  /// space neither come in nor go out, unless [transfers].
  factory of(
    Iterable<AccountTransaction> transactions, {
    bool transfers = false,
  }) {
    var incoming = 0;
    var outgoing = 0;
    for (final AccountTransaction(:amount, :isTransfer) in transactions) {
      if (amount.currency != Currency.eur || (isTransfer && !transfers)) {
        continue;
      }
      if (amount.isNegative) {
        outgoing -= amount.cents;
      } else {
        incoming += amount.cents;
      }
    }
    return MoneyFlow(
      incoming: Money.eur(incoming),
      outgoing: Money.eur(outgoing),
    );
  }

  /// What came in.
  final Money incoming;

  /// What went out, as a positive amount.
  final Money outgoing;

  /// What came in minus what went out.
  Money get net => incoming - outgoing;

  /// Whether nothing moved.
  bool get isZero => incoming.isZero && outgoing.isZero;
}

/// The flow of a budget month.
@immutable
final class MonthFlow {
  /// Creates the flow of [month].
  const new(this.month, this.flow);

  /// The budget month.
  final BudgetMonth month;

  /// What came in and went out.
  final MoneyFlow flow;

  /// The flows of the [count] budget months up to [last], oldest first;
  /// the months before the first transaction are left out.
  static List<MonthFlow> series(
    Iterable<AccountTransaction> transactions, {
    required BudgetMonth last,
    required int startDay,
    int count = 12,
    bool transfers = false,
  }) {
    final byMonth = <BudgetMonth, List<AccountTransaction>>{};
    for (final transaction in transactions) {
      final month = BudgetMonth.containing(
        transaction.bookedAt,
        startDay: startDay,
      );
      (byMonth[month] ??= []).add(transaction);
    }
    if (byMonth.isEmpty) return const [];
    final first = byMonth.keys.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final months = <BudgetMonth>[];
    var month = last;
    while (months.length < count && month.compareTo(first) >= 0) {
      months.insert(0, month);
      month = month.previous;
    }
    return [
      for (final month in months)
        MonthFlow(
          month,
          MoneyFlow.of(byMonth[month] ?? const [], transfers: transfers),
        ),
    ];
  }
}
