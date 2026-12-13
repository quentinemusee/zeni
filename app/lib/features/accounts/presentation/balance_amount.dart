import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';

/// A balance: the expected one large when the bank gives one (booked plus
/// the day's and not yet booked operations), with the booked one small on
/// its right; else the booked one alone.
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
    final amount = Text(
      l10n.formatMoney(expected ?? balance),
      style: (style ?? const TextStyle()).copyWith(fontFeatures: figures),
    );
    if (expected == null || expected == balance) return amount;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(child: amount),
        const SizedBox(width: 8),
        Text(
          l10n.balanceBooked(l10n.formatMoney(balance)),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(fontFeatures: figures),
        ),
      ],
    );
  }
}
