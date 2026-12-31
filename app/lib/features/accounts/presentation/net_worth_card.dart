import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/converted_worth.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// What the space owns: the total, then what it is made of, one currency
/// after the other.
class NetWorthCard extends ConsumerWidget {
  /// Creates the card.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final netWorth = ref.watch(netWorthProvider).value;
    if (netWorth == null || netWorth.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final currencies = netWorth.currencies(ref.watch(mainCurrencyProvider));
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.netWorthTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            // One total per currency, the main one first: they are only added
            // together below, for who asks for it.
            for (final (index, currency) in currencies.indexed) ...[
              if (index > 0) const Divider(height: 32),
              _CurrencyWorth(netWorth: netWorth, currency: currency),
            ],
            if (netWorth.converted case final converted?) ...[
              const Divider(height: 32),
              ConvertedWorthSection(converted),
            ],
          ],
        ),
      ),
    );
  }
}

/// What the space owns in one currency.
class _CurrencyWorth extends StatelessWidget {
  const new({required this.netWorth, required this.currency});

  final NetWorth netWorth;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = context.zeniColors;
    final lines = <(AccountKind, Money)>[
      for (final kind in AccountKind.values)
        if (netWorth.line(kind, currency) case final line?)
          (kind, line.expectedBalance ?? line.balance),
    ];
    // An overdrawn kind has no share of a bar.
    final shares = [
      for (final (kind, amount) in lines)
        if (amount.cents > 0) (kind, amount),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            context.money(
              netWorth.expectedTotal(currency) ?? netWorth.total(currency),
            ),
            style: theme.textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (shares.length > 1) ...[
          const SizedBox(height: 14),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 10,
                child: Row(
                  children: [
                    for (final (index, (kind, amount)) in shares.indexed) ...[
                      if (index > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: amount.cents,
                        child: ColoredBox(
                          color: kind.color(colors),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        for (final (kind, amount) in lines)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: kind.color(colors),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    kind.groupLabel(l10n),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  context.money(amount),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
