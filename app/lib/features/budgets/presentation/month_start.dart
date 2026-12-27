import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/day_picker.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// Lets the user choose the day the budget months of [space] start on.
Future<void> chooseMonthStart(
  BuildContext context,
  WidgetRef ref,
  Space space,
) async {
  if (ReadOnly.refuses(context)) return;
  final controller = ref.read(budgetsControllerProvider.notifier);
  final l10n = context.l10n;
  final day = await chooseDay(
    context,
    title: l10n.settingsMonthStart,
    help: l10n.settingsMonthStartHelp,
    current: space.budgetMonthStartDay,
  );
  if (day == null || day == space.budgetMonthStartDay) return;
  await controller.setMonthStartDay(space.id, day);
}
