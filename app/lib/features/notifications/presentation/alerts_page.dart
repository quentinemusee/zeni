import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/budgets/presentation/month_recap.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/presentation/alerts_offer.dart';
import 'package:zeni/features/notifications/presentation/change_alerts.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/notifications/presentation/threshold_picker.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';

/// What the user wants to be told: sentences that start with « Tell me
/// when… », each turned on or off, with what it needs to know under it.
class AlertsPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(alertSettingsProvider).value;
    final groups = [
      for (final space in [...?ref.watch(spacesProvider).value])
        if (!space.isPersonal) space,
    ];
    void change(AlertSettings Function(AlertSettings settings) change) =>
        changeAlerts(context, ref, change);
    Widget alert(
      AlertKind kind, {
      required IconData icon,
      required String title,
      String? hint,
      List<Widget> details = const [],
    }) => _Alert(
      icon: icon,
      title: title,
      hint: hint,
      on: settings!.kinds.contains(kind),
      onChanged: (on) => change((s) => s.withKind(kind, on: on)),
      details: details,
    );

    return Scaffold(
      appBar: AppBar(title: Text(l10n.alertsTitle)),
      body: settings == null
          ? const WaitingForSync()
          : ListView(
              padding: const EdgeInsets.fromLTRB(
                16,
                0,
                16,
                32,
              ).aboveNavigationBar(context),
              children: [
                const PhoneAlertsNotice(),
                SectionHeader(
                  title: l10n.alertsWhen,
                  padding: const EdgeInsets.fromLTRB(4, 12, 4, 12),
                ),
                alert(
                  AlertKind.budgets,
                  icon: Icons.donut_large_outlined,
                  title: l10n.alertsBudgets,
                  details: [
                    Text(l10n.alertsBudgetsAt),
                    const SizedBox(height: 8),
                    ThresholdPicker(
                      percents: settings.thresholds,
                      onChanged: (percent, {required on}) =>
                          change((s) => s.withThreshold(percent, on: on)),
                    ),
                    const SizedBox(height: 8),
                    _Hint(l10n.alertsBudgetsOwn),
                    for (final group in groups)
                      _GroupSwitch(
                        group: group,
                        on: !settings.mutedSpaces.contains(group.id),
                        onChanged: (on) =>
                            change((s) => s.withBudgetsOf(group.id, on: on)),
                      ),
                  ],
                ),
                _LargeExpenseAlert(limit: settings.largeExpense),
                alert(
                  AlertKind.subscriptions,
                  icon: Icons.autorenew,
                  title: l10n.alertsSubscriptions,
                  hint: l10n.alertsSubscriptionsHint,
                ),
                if (!settings.unsupported.contains(AlertKind.months))
                  alert(
                    AlertKind.months,
                    icon: recapIcon,
                    title: l10n.alertsMonths,
                    hint: l10n.alertsMonthsHint,
                  ),
                alert(
                  AlertKind.banks,
                  icon: Icons.link_off,
                  title: l10n.alertsBanks,
                  hint: l10n.alertsBanksHint,
                ),
                if (groups.isNotEmpty) ...[
                  alert(
                    AlertKind.requests,
                    icon: Icons.how_to_vote_outlined,
                    title: l10n.alertsRequests,
                    hint: l10n.alertsRequestsHint,
                  ),
                  alert(
                    AlertKind.changes,
                    icon: Icons.published_with_changes,
                    title: l10n.alertsChanges,
                    hint: l10n.alertsChangesHint,
                  ),
                  if (!settings.unsupported.contains(AlertKind.contributions))
                    alert(
                      AlertKind.contributions,
                      icon: contributionIcon,
                      title: l10n.alertsContributions,
                      hint: l10n.alertsContributionsHint,
                    ),
                ],
                SectionHeader(
                  title: l10n.alertsLockScreen,
                  padding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
                ),
                _Alert(
                  icon: Icons.visibility_off_outlined,
                  title: l10n.alertsDiscreet,
                  hint: l10n.alertsDiscreetHint,
                  on: settings.discreet,
                  onChanged: (on) => change((s) => s.withDiscretion(on: on)),
                ),
              ],
            ),
    );
  }
}

/// A sentence to turn on or off; its [details] show while it is on.
class _Alert extends StatelessWidget {
  const new({
    required this.icon,
    required this.title,
    required this.on,
    required this.onChanged,
    this.hint,
    this.details = const [],
  });

  final IconData icon;
  final String title;
  final String? hint;
  final bool on;
  final ValueChanged<bool> onChanged;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Durations.medium1,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            secondary: Icon(icon),
            title: Text(title),
            subtitle: hint == null ? null : Text(hint!),
            value: on,
            onChanged: onChanged,
          ),
          if (on && details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: details,
              ),
            ),
        ],
      ),
    ),
  );
}

/// Something to know about what is above.
class _Hint extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Whether the budgets of a shared space count too.
class _GroupSwitch extends StatelessWidget {
  const new({required this.group, required this.on, required this.onChanged});

  final Space group;
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    // Its switch is right under the one of the card.
    contentPadding: const EdgeInsetsDirectional.only(end: 8),
    title: Text(context.l10n.alertsBudgetsOf(group.name ?? '')),
    value: on,
    onChanged: onChanged,
  );
}

/// From which amount on an expense is told, with what it would have told
/// lately: nobody knows what a large expense is without examples.
class _LargeExpenseAlert extends ConsumerWidget {
  const new({required this.limit});

  final Money? limit;

  Future<void> _chooseAnother(
    BuildContext context,
    WidgetRef ref,
    Currency currency,
  ) async {
    final l10n = context.l10n;
    Money? parse(String? text) =>
        switch (Money.tryParse(text ?? '', currency)) {
          final amount? when amount.cents > 0 => amount,
          _ => null,
        };
    final text = await askText(
      context,
      title: l10n.alertsOtherAmount,
      label: l10n.alertsLargeExpensesFrom,
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      unit: currency.code,
      check: (text) => parse(text) == null ? l10n.amountPositive : null,
    );
    final amount = parse(text);
    if (amount == null || !context.mounted) return;
    changeAlerts(context, ref, (s) => s.withLargeExpense(amount));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final expenses = ref.watch(largeExpensesProvider);
    // The limit is a number: each space reads it in its main currency, and
    // so does this page, for the space shown.
    final limit = switch (this.limit) {
      final limit? => Money(limit.cents, expenses.currency),
      null => null,
    };
    final told = [if (limit != null) ...expenses.from(limit)];
    final offered = {...expenses.choices, ?limit}.toList()
      ..sort((a, b) => a.compareTo(b));
    void choose(Money? amount) =>
        changeAlerts(context, ref, (s) => s.withLargeExpense(amount));

    return _Alert(
      icon: Icons.payments_outlined,
      title: l10n.alertsLargeExpenses,
      on: limit != null,
      onChanged: (on) => choose(on ? expenses.suggestion : null),
      details: [
        Text(l10n.alertsLargeExpensesFrom),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final amount in offered)
              ChoiceChip(
                // Settings, not what the user has: they show even when the
                // amounts are hidden.
                label: Text(
                  amount.cents % 100 == 0
                      ? l10n.formatShortMoney(amount)
                      : l10n.formatMoney(amount),
                ),
                selected: amount == limit,
                onSelected: (_) => choose(amount),
              ),
            ActionChip(
              label: Text(l10n.alertsOther),
              onPressed: () =>
                  unawaited(_chooseAnother(context, ref, expenses.currency)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _Hint(
          l10n.alertsLargeExpensesPreview(
            told.length,
            told.firstOrNull?.title ?? '',
            told.isEmpty ? '' : context.money(-told.first.amount),
          ),
        ),
      ],
    );
  }
}
