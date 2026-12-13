import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_blur.dart';

/// A balance, with the expected one under it when the bank gives one;
/// blurred while a manual bank sync runs.
class BalanceAmount extends StatelessWidget {
  /// Creates the amount.
  const new({required this.balance, this.expected, this.style, super.key});

  /// The booked balance.
  final Money balance;

  /// The expected balance (booked plus the day's and pending operations).
  final Money? expected;

  /// The style of [balance].
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => BankSyncBlur(child: _figures(context));

  Widget _figures(BuildContext context) {
    final l10n = context.l10n;
    const figures = [FontFeature.tabularFigures()];
    final amount = Text(
      l10n.formatMoney(balance),
      style: (style ?? const TextStyle()).copyWith(fontFeatures: figures),
    );
    if (expected == null) return amount;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        amount,
        Text(
          l10n.balanceUpcoming(l10n.formatMoney(expected!)),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(fontFeatures: figures),
        ),
      ],
    );
  }
}
