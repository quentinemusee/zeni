import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/home/domain/entities/upcoming_item.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/readable_label.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'upcoming.g.dart';

/// What the space expects in the next weeks, soonest first.
@riverpod
List<UpcomingItem> upcomingItems(Ref ref) => UpcomingItem.list(
  series: ref.watch(recurringSeriesProvider).value ?? const [],
  provisions: ref.watch(provisionsProvider).value ?? const [],
  today: ref.watch(clockProvider),
);

/// A recurring series, as the key of its latest transaction.
typedef SeriesKey = ({String accountId, String signature});

/// The latest transaction of each recurring series: it tells its name and
/// its category better than what the server compares.
@riverpod
Map<SeriesKey, AccountTransaction> latestOfSeries(Ref ref) {
  final transactions =
      ref.watch(transactionsProvider).value ?? const <AccountTransaction>[];
  return {
    for (final series
        in ref.watch(recurringSeriesProvider).value ??
            const <RecurringSeries>[])
      (accountId: series.accountId, signature: series.signature): ?transactions
          .where(
            (t) =>
                t.accountId == series.accountId &&
                t.amount == series.amount &&
                DateUtils.isSameDay(t.bookedAt, series.lastBookedOn),
          )
          .firstOrNull,
  };
}

/// Tells why Zeni expects [series], and lets the user say that it is wrong.
Future<void> _showSeries(
  BuildContext context,
  WidgetRef ref,
  RecurringSeries series,
  String title,
  String? latestId,
) async {
  final action = await showSheet<PageAction>(
    context,
    builder: (context) {
      final l10n = context.l10n;
      final theme = Theme.of(context);
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(
                  l10n.upcomingGuessedWhy,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (latestId != null)
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(l10n.upcomingLatest),
              onTap: () => Navigator.of(context).pop<PageAction>(
                (context, ref) => showTransactionSheet(context, ref, latestId),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.event_busy_outlined),
            title: Text(l10n.upcomingIgnore),
            subtitle: Text(l10n.upcomingIgnoreHint),
            onTap: () => Navigator.of(
              context,
            ).pop<PageAction>((context, ref) => _ignore(context, ref, series)),
          ),
        ],
      );
    },
  );
  if (action != null && context.mounted) await action(context, ref);
}

Future<void> _ignore(
  BuildContext context,
  WidgetRef ref,
  RecurringSeries series,
) async {
  if (ReadOnly.refuses(context)) return;
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(provisionsControllerProvider.notifier);
  if (!await controller.ignoreSeries(series)) return;
  showMessageOn(
    messenger,
    l10n.upcomingIgnored,
    action: l10n.undo,
    onAction: () => unawaited(controller.restoreSeries(series)),
  );
}

/// Something expected: a payment that comes back, guessed by Zeni, or a
/// yearly expense of the user. A tap tells more.
class UpcomingTile extends ConsumerWidget {
  /// Creates the tile of [item].
  const new({required this.item, super.key});

  /// What is expected.
  final UpcomingItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final today = ref.watch(clockProvider);
    final categories = ref.watch(categoriesByIdProvider);
    final due = l10n.formatDue(item.dueOn, today).capitalized;
    final (
      String title,
      Category? category,
      String details,
      VoidCallback? onTap,
    ) = switch (item) {
      UpcomingSeries(:final series) => () {
        final latest = ref.watch(
          latestOfSeriesProvider,
        )[(accountId: series.accountId, signature: series.signature)];
        final title = latest?.title ?? readableLabel(series.signature);
        return (
          title,
          categories[latest?.categoryId],
          '$due · ${l10n.upcomingGuessed}',
          () => unawaited(_showSeries(context, ref, series, title, latest?.id)),
        );
      }(),
      UpcomingProvision(:final provision) => (
        provision.name,
        categories[provision.categoryId],
        '$due · ${l10n.upcomingProvision}',
        () => unawaited(openForm(context, ProvisionRoute(id: provision.id))),
      ),
    };
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: CategoryAvatar(category: category),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(
        context.money(item.amount, signed: true),
        style: theme.textTheme.bodyLarge?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
          color: item.amount.isNegative ? null : context.zeniColors.income,
        ),
      ),
      onTap: onTap,
    );
  }
}

/// What is expected in the next weeks, folded above the operations of
/// today.
class UpcomingSection extends ConsumerWidget {
  /// Creates the section.
  const new({this.incoming, super.key});

  /// Only what comes in, or what goes out; both when `null`.
  final bool? incoming;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final items = [
      for (final item in ref.watch(upcomingItemsProvider))
        if (incoming == null || item.amount.isNegative != incoming) item,
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    // One total per currency, the main one first: nothing is added to it.
    final totals = [
      for (final currency in mainFirst(
        items.map((item) => item.amount.currency),
        ref.watch(mainCurrencyProvider),
      ))
        items
            .where((item) => item.amount.currency == currency)
            .fold(Money.zero(currency), (sum, item) => sum + item.amount),
    ];
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: ExpansionTile(
        // A key of its own: it would read the scroll offset the page keeps
        // under the same one as its state.
        key: const PageStorageKey('upcoming'),
        shape: const Border(),
        leading: const Icon(Icons.schedule),
        title: Text(l10n.upcomingTitle),
        subtitle: Text(
          l10n.ringExpected(
            totals
                .map((total) => context.money(total, signed: true))
                .join(', '),
          ),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        children: [for (final item in items) UpcomingTile(item: item)],
      ),
    );
  }
}
