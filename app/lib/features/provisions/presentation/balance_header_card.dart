import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';

/// Solde / Réservé / Disponible of the personal space, one card per
/// currency; nothing until the server computed it.
class BalanceHeaderCard extends ConsumerWidget {
  /// Creates the card.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final headers = ref.watch(balanceHeaderProvider).value ?? const [];
    return Column(
      children: [for (final header in headers) _HeaderCard(header: header)],
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const new({required this.header});

  final BalanceHeader header;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.headerAvailable, style: theme.textTheme.titleSmall),
            Text(
              l10n.formatMoney(header.available),
              style: theme.textTheme.headlineMedium?.copyWith(
                color: header.available.isNegative
                    ? theme.colorScheme.error
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            _Line(label: l10n.headerBalance, amount: header.balance),
            if (!header.reserved.isZero)
              _Line(label: l10n.headerReserved, amount: -header.reserved),
            if (!header.plannedOut.isZero)
              _Line(label: l10n.headerPlanned, amount: -header.plannedOut),
            _Line(label: l10n.headerMonthEnd, amount: header.monthEnd),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const new({required this.label, required this.amount});

  final String label;
  final Money amount;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(context.l10n.formatMoney(amount), style: style),
        ],
      ),
    );
  }
}
