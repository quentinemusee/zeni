import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/presentation/change_alerts.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/notifications/presentation/threshold_picker.dart';

/// From which parts of a budget the user is told; opens the choice.
class BudgetAlertsTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.progress, required this.spaceId, super.key});

  /// The budget.
  final BudgetProgress progress;

  /// The space of the budget.
  final String spaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final settings = ref.watch(alertSettingsProvider).value;
    if (settings == null) return const SizedBox.shrink();
    final isOn =
        settings.kinds.contains(AlertKind.budgets) &&
        !settings.mutedSpaces.contains(spaceId);
    final percents = settings.thresholdsOf(progress.budgetId);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: Icon(
        isOn && percents.isNotEmpty
            ? Icons.notifications_outlined
            : Icons.notifications_off_outlined,
      ),
      title: Text(l10n.alertsTitle),
      subtitle: Text(
        !isOn
            ? l10n.budgetAlertsOff
            : percents.isEmpty
            ? l10n.budgetAlertsNone
            : l10n.budgetAlertsAt(percents.map(l10n.percent).join(', ')),
      ),
      onTap: () => unawaited(
        isOn
            ? showSheet<void>(
                context,
                builder: (_) => _BudgetAlerts(
                  budgetId: progress.budgetId,
                  budgeted: progress.available,
                ),
              )
            : const AlertsRoute().push<void>(context),
      ),
    );
  }
}

class _BudgetAlerts extends ConsumerWidget {
  const new({required this.budgetId, required this.budgeted});

  final String budgetId;
  final Money budgeted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final settings = ref.watch(alertSettingsProvider).value;
    if (settings == null) return const SizedBox.shrink();
    final hasItsOwn = settings.ownThresholds.containsKey(budgetId);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      children: [
        Text(l10n.budgetAlertsTitle, style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          hasItsOwn ? l10n.budgetAlertsOwn : l10n.budgetAlertsUsual,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),
        ThresholdPicker(
          percents: settings.thresholdsOf(budgetId),
          budgeted: budgeted,
          onChanged: (percent, {required on}) => changeAlerts(
            context,
            ref,
            (s) => s.withThreshold(percent, on: on, budgetId: budgetId),
          ),
        ),
        if (hasItsOwn)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => changeAlerts(
                context,
                ref,
                (s) => s.withUsualThresholds(budgetId),
              ),
              child: Text(l10n.budgetAlertsReset),
            ),
          ),
      ],
    );
  }
}
