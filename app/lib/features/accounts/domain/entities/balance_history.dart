import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The balance of an account at the end of a day.
@immutable
final class DayBalance {
  /// Creates the balance of [date].
  const new(this.date, this.balance);

  /// The day.
  final DateTime date;

  /// The balance at the end of the day.
  final Money balance;
}

/// The balances of [account] over the [days] days up to [today], oldest
/// first: today's balance, minus what was booked since each day.
///
/// It starts at the first of its [transactions] when they do not go back far
/// enough, and is empty when they tell nothing (a manual account).
List<DayBalance> balanceHistory(
  Account account,
  Iterable<AccountTransaction> transactions, {
  required DateTime today,
  int days = 30,
}) {
  final last = DateTime.utc(today.year, today.month, today.day);
  final expected = account.expectedBalance;
  final moved = <int, int>{};
  int? oldest;
  for (final transaction in transactions) {
    if (transaction.accountId != account.id ||
        transaction.amount.currency != account.balance.currency ||
        // Without an expected balance, the bank does not count them yet.
        (transaction.isPending && expected == null)) {
      continue;
    }
    final date = transaction.bookedAt;
    final age = last
        .difference(DateTime.utc(date.year, date.month, date.day))
        .inDays;
    // What is dated after today is already in today's balance.
    final day = age < 0 ? 0 : age;
    moved[day] = (moved[day] ?? 0) + transaction.amount.cents;
    if (oldest == null || day > oldest) oldest = day;
  }
  if (oldest == null) return const [];

  final length = oldest + 1 < days ? oldest + 1 : days;
  var cents = (expected ?? account.balance).cents;
  final result = <DayBalance>[];
  for (var age = 0; age < length; age++) {
    result.insert(
      0,
      DayBalance(
        DateTime(today.year, today.month, today.day - age),
        Money(cents, account.balance.currency),
      ),
    );
    cents -= moved[age] ?? 0;
  }
  return result;
}
