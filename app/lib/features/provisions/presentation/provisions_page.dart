import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';

/// The provisions and the recurring series of the personal space.
class ProvisionsPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final provisions = ref.watch(provisionsProvider).value ?? const [];
    final recurring = ref.watch(recurringSeriesProvider).value ?? const [];

    ref.listen(provisionsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.provisionsTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => const ProvisionRoute().go(context),
        icon: const Icon(Icons.add),
        label: Text(l10n.provisionAdd),
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(provisionsControllerProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Text(l10n.provisionsSection, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (provisions.isEmpty)
              Text(l10n.provisionsEmpty, style: theme.textTheme.bodyMedium)
            else
              for (final provision in provisions)
                _ProvisionCard(provision: provision),
            const SizedBox(height: 24),
            Text(l10n.recurringSection, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (recurring.isEmpty)
              Text(l10n.recurringEmpty, style: theme.textTheme.bodyMedium)
            else
              for (final series in recurring) _SeriesTile(series: series),
          ],
        ),
      ),
    );
  }
}

class _ProvisionCard extends ConsumerWidget {
  const new({required this.provision});

  final Provision provision;

  Future<void> _adjust(WidgetRef ref, PaidOccurrence paid) => ref
      .read(provisionsControllerProvider.notifier)
      .save(
        provisionId: provision.id,
        name: provision.name,
        amount: paid.paid,
        categoryId: provision.categoryId,
        dueDates: provision.dueDates,
        matchPattern: provision.matchPattern,
        tolerancePercent: provision.tolerancePercent,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final upcoming = provision.upcoming;
    final paid = provision.lastPaid;
    final difference = provision.lastDifference;
    final busy = ref.watch(provisionsControllerProvider).isLoading;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => ProvisionRoute(id: provision.id).go(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      provision.name,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  Text(l10n.formatMoney(provision.amount)),
                ],
              ),
              if (upcoming != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: provision.amount.cents <= 0
                      ? 0
                      : (upcoming.reserved.cents / provision.amount.cents)
                            .clamp(0, 1)
                            .toDouble(),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.provisionReserved(
                    l10n.formatMoney(upcoming.reserved),
                    l10n.formatMoney(provision.amount),
                  ),
                ),
                Text(l10n.provisionNextDue(l10n.formatDate(upcoming.dueOn))),
              ],
              if (!provision.share.isZero)
                Text(l10n.provisionShare(l10n.formatMoney(provision.share))),
              if (paid != null) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.provisionLastPaid(
                    l10n.formatMoney(paid.paid),
                    l10n.formatDate(paid.dueOn),
                  ),
                ),
                if (!paid.shortfall.isZero)
                  Text(
                    l10n.provisionShortfall(l10n.formatMoney(paid.shortfall)),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                if (difference != null) ...[
                  Text(
                    difference.isNegative
                        ? l10n.provisionLess(l10n.formatMoney(-difference))
                        : l10n.provisionMore(l10n.formatMoney(difference)),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: busy ? null : () => _adjust(ref, paid),
                      child: Text(
                        l10n.provisionAdjust(l10n.formatMoney(paid.paid)),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SeriesTile extends StatelessWidget {
  const new({required this.series});

  final RecurringSeries series;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(series.isDebit ? Icons.north_east : Icons.south_west),
      title: Text(series.signature),
      subtitle: Text(
        [
          l10n.recurringNext(l10n.formatDate(series.nextDueOn)),
          if (series.expected) l10n.recurringExpected,
        ].join(' · '),
      ),
      trailing: Text(l10n.formatMoney(series.amount)),
    );
  }
}
