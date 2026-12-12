import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The transactions booked on one day.
@immutable
final class TransactionDay {
  /// Creates a day.
  const new(this.date, this.transactions);

  /// The day.
  final DateTime date;

  /// Its transactions, pending ones first.
  final List<AccountTransaction> transactions;

  /// Groups [transactions] by booking day, most recent day first.
  static List<TransactionDay> group(Iterable<AccountTransaction> transactions) {
    final byDay = <DateTime, List<AccountTransaction>>{};
    for (final transaction in transactions) {
      final day = DateTime(
        transaction.bookedAt.year,
        transaction.bookedAt.month,
        transaction.bookedAt.day,
      );
      (byDay[day] ??= []).add(transaction);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final day in days)
        TransactionDay(
          day,
          byDay[day]!..sort((a, b) {
            if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
            return a.id.compareTo(b.id);
          }),
        ),
    ];
  }
}
