import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The expenses of the last three months, to choose from which amount on an
/// expense is a large one with real examples.
@immutable
final class LargeExpenses {
  const new _(this.currency, this._largestFirst);

  /// Keeps the [transactions] in [currency] booked during the [days] before
  /// [today] for which [isExpense] holds: the limit is an amount in the main
  /// currency of a space, and nothing in another one is compared with it.
  factory of(
    Iterable<AccountTransaction> transactions, {
    required DateTime today,
    required bool Function(AccountTransaction transaction) isExpense,
    Currency currency = Currency.eur,
    int days = 90,
  }) {
    final since = DateTime(today.year, today.month, today.day - days);
    return LargeExpenses._(
      currency,
      [
        for (final transaction in transactions)
          if (transaction.amount.isNegative &&
              transaction.amount.currency == currency &&
              !transaction.isPending &&
              !transaction.bookedAt.isBefore(since) &&
              isExpense(transaction))
            transaction,
      ]..sort((a, b) {
        final byAmount = a.amount.compareTo(b.amount);
        return byAmount != 0 ? byAmount : a.id.compareTo(b.id);
      }),
    );
  }

  /// The currency of the limit: the main one of the space shown.
  final Currency currency;

  /// The amounts offered, in [currency].
  List<Money> get choices {
    final unit = Money.tryParse('1', currency)!.cents;
    return [for (final amount in _amounts) Money(amount * unit, currency)];
  }

  static const _amounts = [100, 200, 500, 1000];

  /// How many alerts a month are still welcome.
  static const _perMonth = 2;

  final List<AccountTransaction> _largestFirst;

  /// The expenses of at least [amount], largest first.
  List<AccountTransaction> from(Money amount) => [
    ..._largestFirst.takeWhile(
      (expense) => amount.compareTo(-expense.amount) <= 0,
    ),
  ];

  /// The lowest of [choices] that would not have told too many.
  Money get suggestion => choices.firstWhere(
    (amount) => from(amount).length <= _perMonth * 3,
    orElse: () => choices.last,
  );
}
