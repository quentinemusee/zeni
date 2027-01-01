import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';

/// A payment that comes back and that a member told Zeni to stop expecting
/// (`public.ignored_series`).
@immutable
final class IgnoredSeries {
  /// Creates a dismissed series.
  const new({
    required this.signature,
    required this.isDebit,
    required this.currency,
  });

  /// What dismissing [series] leaves.
  new of(RecurringSeries series)
    : this(
        signature: series.signature,
        isDebit: series.isDebit,
        currency: series.amount.currency,
      );

  /// The merchant signature shared by its transactions.
  final String signature;

  /// Whether money went out: a refund that comes back is not the bill of
  /// the same name.
  final bool isDebit;

  /// The currency of its transactions.
  final Currency currency;

  @override
  bool operator ==(Object other) =>
      other is IgnoredSeries &&
      other.signature == signature &&
      other.isDebit == isDebit &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(signature, isDebit, currency);
}
