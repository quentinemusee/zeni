import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// One part of a split being edited.
@immutable
final class SplitPart {
  /// Creates a part.
  const new({required this.amount, this.categoryId});

  /// Its category, once chosen.
  final String? categoryId;

  /// Its amount, of the transaction's sign.
  final Money amount;

  @override
  bool operator ==(Object other) =>
      other is SplitPart &&
      other.categoryId == categoryId &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(categoryId, amount);
}

/// A transaction being split into categories.
@immutable
final class SplitDraft {
  /// Creates the draft of a transaction of amount [total].
  const new(this.total, this.parts);

  /// The transaction amount.
  final Money total;

  /// The parts so far.
  final List<SplitPart> parts;

  /// What is left to give a category (of the transaction's sign while some
  /// is left).
  Money get remaining => Money(
    total.cents - parts.fold(0, (sum, part) => sum + part.amount.cents),
    total.currency,
  );

  /// Whether the draft can be saved: at least two parts, each with a
  /// category and a non-zero amount of the transaction's sign, adding up to
  /// the total.
  bool get isValid =>
      parts.length >= 2 &&
      remaining.isZero &&
      parts.every(
        (part) =>
            part.categoryId != null &&
            !part.amount.isZero &&
            part.amount.isNegative == total.isNegative,
      );
}
