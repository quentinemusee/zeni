import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// Transactions to sort that share one label: one decision sorts them all.
@immutable
final class LabelGroup {
  /// Creates a group of at least one transaction, newest first.
  const new(this.transactions);

  /// Its transactions, newest first.
  final List<AccountTransaction> transactions;

  /// The latest one, which stands for the group.
  AccountTransaction get latest => transactions.first;

  /// How many transactions the decision sorts.
  int get count => transactions.length;

  /// Whether money comes in.
  bool get isIncoming => !latest.amount.isNegative;

  /// The sum of their amounts.
  Money get total => transactions
      .skip(1)
      .fold(latest.amount, (sum, transaction) => sum + transaction.amount);

  /// Groups [transactions] (to sort) by space, label, direction and
  /// currency: the largest groups first, then the largest amounts.
  static List<LabelGroup> of(Iterable<AccountTransaction> transactions) {
    final groups = <Object, List<AccountTransaction>>{};
    for (final transaction in transactions) {
      final key = (
        // Without a label, a transaction is alone.
        transaction.normalizedLabel.isEmpty ? transaction.id : '',
        transaction.spaceId,
        transaction.normalizedLabel,
        transaction.amount.isNegative,
        transaction.amount.currency,
      );
      (groups[key] ??= []).add(transaction);
    }
    return [
      for (final group in groups.values)
        LabelGroup(
          group..sort((a, b) {
            final byDate = b.bookedAt.compareTo(a.bookedAt);
            return byDate != 0 ? byDate : a.id.compareTo(b.id);
          }),
        ),
    ]..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      if (byCount != 0) return byCount;
      final byTotal = b.total.cents.abs().compareTo(a.total.cents.abs());
      return byTotal != 0 ? byTotal : a.latest.id.compareTo(b.latest.id);
    });
  }
}
