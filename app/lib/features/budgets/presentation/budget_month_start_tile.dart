import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// The day the budget months of the personal space start on.
class BudgetMonthStartTile extends ConsumerWidget {
  /// Creates the tile.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final space = ref.watch(currentSpaceProvider).value;
    final busy = ref.watch(budgetsControllerProvider).isLoading;

    if (space == null) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.event_repeat_outlined),
      title: Text(l10n.settingsMonthStart),
      subtitle: Text(l10n.settingsMonthStartDay(space.budgetMonthStartDay)),
      enabled: !busy,
      onTap: () async {
        if (ReadOnly.refuses(context)) return;
        final day = await showDialog<int>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: Text(l10n.settingsMonthStart),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text(l10n.settingsMonthStartHelp),
              ),
              for (var day = 1; day <= 31; day++)
                SimpleDialogOption(
                  onPressed: () => Navigator.of(dialogContext).pop(day),
                  child: Text(
                    l10n.settingsMonthStartDay(day),
                    style: day == space.budgetMonthStartDay
                        ? TextStyle(
                            color: Theme.of(dialogContext).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        );
        if (day != null && day != space.budgetMonthStartDay) {
          unawaited(
            ref.read(budgetsControllerProvider.notifier).setMonthStartDay(day),
          );
        }
      },
    );
  }
}
