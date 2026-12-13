import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';

/// A balance and, when the bank gives one, its expected balance (booked plus
/// the day's and not yet booked operations).
///
/// The lower of the two is the amount to rely on: it is shown large, the
/// other one small on its right, named.
class BalanceAmount extends StatelessWidget {
  /// Creates the amount.
  const new({required this.balance, this.expected, this.style, super.key});

  /// The booked balance.
  final Money balance;

  /// The expected balance (booked plus the day's and pending operations).
  final Money? expected;

  /// The style of the main amount.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    const figures = [FontFeature.tabularFigures()];
    final expected = this.expected;
    final comparable =
        expected != null && expected.currency == balance.currency;
    // Shown large: the expected balance unless it is above the booked one.
    final expectedFirst = comparable && expected.cents <= balance.cents;
    final main = expectedFirst ? expected : balance;
    final amount = Text(
      l10n.formatMoney(main),
      style: (style ?? const TextStyle()).copyWith(fontFeatures: figures),
    );
    if (!comparable || expected.cents == balance.cents) return amount;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(child: amount),
        const SizedBox(width: 8),
        Text(
          expectedFirst
              ? l10n.balanceBooked(l10n.formatMoney(balance))
              : l10n.balanceUpcoming(l10n.formatMoney(expected)),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(fontFeatures: figures),
        ),
      ],
    );
  }
}
