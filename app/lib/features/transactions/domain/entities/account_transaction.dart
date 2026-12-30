import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// A transaction of a bank account.
@immutable
final class AccountTransaction {
  /// Creates a transaction.
  const new({
    required this.id,
    required this.accountId,
    required this.spaceId,
    required this.bookedAt,
    required this.amount,
    required this.rawLabel,
    required this.normalizedLabel,
    this.wholeLabel,
    this.counterparty,
    this.isPending = false,
    this.isTransfer = false,
    this.splitCount = 1,
    this.categoryId,
    this.manuallyCategorized = false,
    this.sharedSpaceId,
    this.paidBy,
  });

  /// The transaction id.
  final String id;

  /// The account it belongs to.
  final String accountId;

  /// The space of that account; for a shared expense of an account the user
  /// cannot see, the shared space.
  final String spaceId;

  /// The booking date (a day, without time).
  final DateTime bookedAt;

  /// Negative for money going out.
  final Money amount;

  /// The label as the bank gives it.
  final String rawLabel;

  /// The same with the name whole, when the bank cut it short and another
  /// label tells its end.
  final String? wholeLabel;

  /// The label without dates, numbers and punctuation, used by the rules.
  final String normalizedLabel;

  /// The other party, when the bank gives it.
  final String? counterparty;

  /// Not booked yet: the bank may still change it.
  final bool isPending;

  /// One leg of a transfer between two accounts of the space.
  final bool isTransfer;

  /// How many categories it is split into.
  final int splitCount;

  /// Its category, when it has a single one.
  final String? categoryId;

  /// Whether a member chose its category.
  final bool manuallyCategorized;

  /// The shared space it is a shared expense of, if any.
  final String? sharedSpaceId;

  /// The member who paid it, when it is a shared expense.
  final String? paidBy;

  /// Whether it is a shared expense.
  bool get isShared => sharedSpaceId != null;

  /// Whether it is split into several categories.
  bool get isSplit => splitCount > 1;

  @override
  bool operator ==(Object other) =>
      other is AccountTransaction &&
      other.id == id &&
      other.accountId == accountId &&
      other.spaceId == spaceId &&
      other.bookedAt == bookedAt &&
      other.amount == amount &&
      other.rawLabel == rawLabel &&
      other.wholeLabel == wholeLabel &&
      other.normalizedLabel == normalizedLabel &&
      other.counterparty == counterparty &&
      other.isPending == isPending &&
      other.isTransfer == isTransfer &&
      other.splitCount == splitCount &&
      other.categoryId == categoryId &&
      other.manuallyCategorized == manuallyCategorized &&
      other.sharedSpaceId == sharedSpaceId &&
      other.paidBy == paidBy;

  @override
  int get hashCode => Object.hash(
    id,
    accountId,
    spaceId,
    bookedAt,
    amount,
    rawLabel,
    wholeLabel,
    normalizedLabel,
    counterparty,
    isPending,
    isTransfer,
    splitCount,
    categoryId,
    manuallyCategorized,
    sharedSpaceId,
    paidBy,
  );

  @override
  String toString() => 'AccountTransaction($id, $rawLabel, $amount)';
}
