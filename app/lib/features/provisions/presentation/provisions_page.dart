import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/pace_bar.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/home/presentation/upcoming.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/transactions/domain/entities/readable_label.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The provisions and the recurring series of the space.
class ProvisionsPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final provisions = ref.watch(provisionsProvider).value ?? const [];
    // What is still expected first, then in the order of the month.
    final recurring = [...?ref.watch(recurringSeriesProvider).value]
      ..sort(
        (a, b) => a.expected != b.expected
            ? (a.expected ? -1 : 1)
            : a.nextDueOn.compareTo(b.nextDueOn),
      );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.provisionsTitle)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(openForm(context, const ProvisionRoute())),
        icon: const Icon(Icons.add),
        label: Text(l10n.provisionAdd),
      ),
      body: RefreshPlaceholders(
        onRefresh: () =>
            ref.read(provisionsControllerProvider.notifier).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            16,
            16,
            16,
            96,
          ).aboveNavigationBar(context),
          children: [
            SectionHeader(
              title: l10n.provisionsSection,
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            ),
            if (provisions.isEmpty)
              Text(l10n.provisionsEmpty, style: theme.textTheme.bodyMedium)
            else
              for (final (index, provision) in provisions.indexed) ...[
                if (index > 0) const SizedBox(height: 12),
                _ProvisionCard(provision: provision),
              ],
            SectionHeader(title: l10n.recurringSection),
            if (recurring.isEmpty)
              Text(l10n.recurringEmpty, style: theme.textTheme.bodyMedium)
            else
              Card(
                child: Column(
                  children: [
                    for (final series in recurring) _SeriesTile(series: series),
                  ],
                ),
              ),
            if (dismissedSeries(ref).isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Card(child: DismissedSeriesTile()),
              ),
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
        onTap: () =>
            unawaited(openForm(context, ProvisionRoute(id: provision.id))),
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
                  Text(context.money(provision.amount)),
                ],
              ),
              if (upcoming != null) ...[
                const SizedBox(height: 8),
                PaceBar(
                  share: provision.amount.cents <= 0
                      ? 0
                      : upcoming.reserved.cents / provision.amount.cents,
                  color: context.zeniColors.indigo,
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.provisionReserved(
                    context.money(upcoming.reserved),
                    context.money(provision.amount),
                  ),
                ),
                Text(l10n.provisionNextDue(l10n.formatDate(upcoming.dueOn))),
              ],
              if (!provision.share.isZero)
                Text(l10n.provisionShare(context.money(provision.share))),
              if (paid != null) ...[
                const SizedBox(height: 8),
                Text(
                  l10n.provisionLastPaid(
                    context.money(paid.paid),
                    l10n.formatDate(paid.dueOn),
                  ),
                ),
                if (!paid.shortfall.isZero)
                  Text(
                    l10n.provisionShortfall(context.money(paid.shortfall)),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                if (difference != null) ...[
                  Text(
                    difference.isNegative
                        ? l10n.provisionLess(context.money(-difference))
                        : l10n.provisionMore(context.money(difference)),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              if (ReadOnly.refuses(context)) return;
                              unawaited(_adjust(ref, paid));
                            },
                      child: Text(
                        l10n.provisionAdjust(context.money(paid.paid)),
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

/// An operation that comes back every month, named after its latest one.
class _SeriesTile extends ConsumerWidget {
  const new({required this.series});

  final RecurringSeries series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final latest = ref.watch(
      latestOfSeriesProvider,
    )[(accountId: series.accountId, signature: series.signature)];
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: CategoryAvatar(
        category: ref.watch(categoriesByIdProvider)[latest?.categoryId],
      ),
      title: Text(
        latest?.title ?? readableLabel(series.signature),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        series.expected
            ? l10n
                  .formatDue(series.nextDueOn, ref.watch(clockProvider))
                  .capitalized
            : l10n.recurringDone,
      ),
      trailing: Text(
        context.money(series.amount, signed: true),
        style: theme.textTheme.bodyLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
          color: series.isDebit ? null : context.zeniColors.income,
        ),
      ),
      onTap: latest == null
          ? null
          : () => unawaited(showTransactionSheet(context, ref, latest.id)),
    );
  }
}
