import 'package:meta/meta.dart';
import 'package:zeni/core/money/currencies.dart';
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

  /// Sums the [transactions] in one currency: [main], or when none of them
  /// is in it the currency of the first one, as on the page of an account in
  /// another currency. Amounts of two currencies are never added. Transfers
  /// between two accounts of the space neither come in nor go out, unless
  /// [transfers].
  factory of(
    Iterable<AccountTransaction> transactions, {
    bool transfers = false,
    Currency main = Currency.eur,
  }) {
    final currency =
        transactions.any((transaction) => transaction.amount.currency == main)
        ? main
        : transactions.firstOrNull?.amount.currency ?? main;
    var incoming = 0;
    var outgoing = 0;
    for (final AccountTransaction(:amount, :isTransfer) in transactions) {
      if (amount.currency != currency || (isTransfer && !transfers)) {
        continue;
      }
      if (amount.isNegative) {
        outgoing -= amount.cents;
      } else {
        incoming += amount.cents;
      }
    }
    return MoneyFlow(
      incoming: Money(incoming, currency),
      outgoing: Money(outgoing, currency),
    );
  }

  /// One flow per currency of the [transactions], [main] first, then by code:
  /// what a list tells leaves none of them out. Those in which nothing moved
  /// are skipped, unless nothing moved at all.
  static List<MoneyFlow> each(
    Iterable<AccountTransaction> transactions, {
    required Currency main,
    bool transfers = false,
  }) {
    final flows = [
      for (final currency in mainFirst(
        transactions.map((transaction) => transaction.amount.currency),
        main,
      ))
        MoneyFlow.of(
          transactions.where((t) => t.amount.currency == currency),
          transfers: transfers,
          main: currency,
        ),
    ];
    final moved = [
      for (final flow in flows)
        if (!flow.isZero) flow,
    ];
    return moved.isNotEmpty
        ? moved
        : [flows.firstOrNull ?? MoneyFlow.of(const [], main: main)];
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

  /// What the [transactions] of [months] moved in the other currencies than
  /// theirs, by code: a [series] leaves it out.
  static List<MoneyFlow> leftOut(
    List<MonthFlow> months,
    Iterable<AccountTransaction> transactions, {
    required int startDay,
  }) {
    if (months.isEmpty) return const [];
    final currency = months.first.flow.net.currency;
    final shown = {for (final month in months) month.month};
    final others = transactions.where(
      (transaction) =>
          transaction.amount.currency != currency &&
          shown.contains(
            BudgetMonth.containing(transaction.bookedAt, startDay: startDay),
          ),
    );
    return [
      for (final flow in MoneyFlow.each(others, main: currency))
        if (!flow.isZero) flow,
    ];
  }

  /// The flows of the [count] budget months up to [last], oldest first;
  /// the months before the first transaction are left out. All of them are
  /// in one currency, as they are compared: [main], or the first by code in
  /// which something moved when nothing did in it.
  static List<MonthFlow> series(
    Iterable<AccountTransaction> transactions, {
    required BudgetMonth last,
    required int startDay,
    int count = 12,
    bool transfers = false,
    Currency main = Currency.eur,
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
    final currency = MoneyFlow.each(
      transactions,
      main: main,
      transfers: transfers,
    ).first.net.currency;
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
          MoneyFlow.of(
            (byMonth[month] ?? const []).where(
              (transaction) => transaction.amount.currency == currency,
            ),
            transfers: transfers,
            main: currency,
          ),
        ),
    ];
  }
}
