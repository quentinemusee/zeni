import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_tiles.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_updates.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Shows how what is available is computed. Each part leads to what it is
/// made of.
Future<void> showAvailable(BuildContext context) => showSheet<void>(
  context,
  builder: (sheetContext) {
    void open(VoidCallback go) {
      Navigator.of(sheetContext).pop();
      go();
    }

    return AvailableSheet(
      onBalance: () => open(() => const AccountsRoute().go(context)),
      onPlans: () =>
          open(() => unawaited(const ProvisionsRoute().push<void>(context))),
      onKeep: () => open(() => unawaited(addHomeWidget(context))),
    );
  },
);

/// The computation of what is available, one currency after the other.
class AvailableSheet extends ConsumerWidget {
  /// Creates the content of the sheet.
  const new({
    required this.onBalance,
    required this.onPlans,
    required this.onKeep,
    super.key,
  });

  /// Shows the accounts.
  final VoidCallback onBalance;

  /// Shows the yearly expenses and the recurring operations.
  final VoidCallback onPlans;

  /// Puts what is available on the home screen of the phone.
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    // The main currency first: it is the one of the ring.
    final main = ref.watch(mainCurrencyProvider);
    final headers = [...?ref.watch(balanceHeaderProvider).value]
      ..sort((a, b) {
        final (first, second) = (a.balance.currency, b.balance.currency);
        if ((first == main) != (second == main)) return first == main ? -1 : 1;
        return first.code.compareTo(second.code);
      });
    final uncounted =
        ref.watch(currentBudgetOverviewProvider).value?.uncounted ??
        const <Money>[];
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Semantics(
              header: true,
              child: Text(
                l10n.availableTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
          for (final (index, header) in headers.indexed) ...[
            if (index > 0) const Divider(height: 24),
            _Line(
              icon: Icons.account_balance_wallet_outlined,
              label: l10n.headerBalance,
              help: l10n.availableBalanceHelp,
              amount: header.balance,
              onTap: onBalance,
            ),
            _Line(
              icon: Icons.remove,
              label: l10n.headerReserved,
              help: l10n.availableReservedHelp,
              amount: -header.reserved,
              onTap: onPlans,
            ),
            _Line(
              icon: Icons.remove,
              label: l10n.headerPlanned,
              help: l10n.availablePlannedHelp,
              amount: -header.plannedOut,
              onTap: onPlans,
            ),
            _Line(
              icon: Icons.drag_handle,
              label: l10n.headerAvailable,
              help: l10n.availableHelp,
              amount: header.available,
              strong: true,
            ),
            const Divider(indent: 24, endIndent: 24),
            _Line(
              icon: Icons.flag_outlined,
              label: l10n.headerMonthEnd,
              help: l10n.availableMonthEndHelp,
              amount: header.monthEnd,
            ),
          ],
          if (uncounted.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Text(
                l10n.uncountedSpending(
                  uncounted.map((amount) => context.money(amount)).join(', '),
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          if (!(ref.watch(homeWidgetUpdatesProvider).value ?? true)) ...[
            const Divider(indent: 24, endIndent: 24),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.widgets_outlined),
              title: Text(l10n.widgetKeep),
              onTap: onKeep,
            ),
          ],
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.help,
    required this.amount,
    this.strong = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String help;
  final Money amount;
  final bool strong;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = strong
        ? theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)
        : theme.textTheme.titleMedium;
    return ActionTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: Icon(icon),
      title: Text(label, style: strong ? theme.textTheme.titleMedium : null),
      subtitle: Text(help),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.money(amount),
            style: style?.copyWith(
              color: theme.colorScheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (onTap != null) const Icon(Icons.chevron_right),
        ],
      ),
      onTap: onTap,
    );
  }
}
