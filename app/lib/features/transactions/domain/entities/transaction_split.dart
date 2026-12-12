import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// The part of a transaction counted in one category.
@immutable
final class TransactionSplit {
  /// Creates a split.
  const new({
    required this.id,
    required this.transactionId,
    required this.categoryId,
    required this.amount,
  });

  /// The split id.
  final String id;

  /// The transaction it belongs to.
  final String transactionId;

  /// Its category.
  final String categoryId;

  /// Its amount, of the transaction's sign.
  final Money amount;

  @override
  bool operator ==(Object other) =>
      other is TransactionSplit &&
      other.id == id &&
      other.transactionId == transactionId &&
      other.categoryId == categoryId &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(id, transactionId, categoryId, amount);
}
