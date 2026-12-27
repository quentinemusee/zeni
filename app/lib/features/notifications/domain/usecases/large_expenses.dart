import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The expenses of the last three months, to choose from which amount on an
/// expense is a large one with real examples.
@immutable
final class LargeExpenses {
  const new _(this._largestFirst);

  /// Keeps the euro [transactions] booked during the [days] before [today]
  /// for which [isExpense] holds.
  factory of(
    Iterable<AccountTransaction> transactions, {
    required DateTime today,
    required bool Function(AccountTransaction transaction) isExpense,
    int days = 90,
  }) {
    final since = DateTime(today.year, today.month, today.day - days);
    return LargeExpenses._(
      [
        for (final transaction in transactions)
          if (transaction.amount.isNegative &&
              transaction.amount.currency == Currency.eur &&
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

  /// The amounts offered.
  static const choices = [
    Money.eur(100_00),
    Money.eur(200_00),
    Money.eur(500_00),
    Money.eur(1000_00),
  ];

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
