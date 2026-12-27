import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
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
  final day = await showDialog<int>(
    context: context,
    builder: (_) => _DayPicker(current: space.budgetMonthStartDay),
  );
  if (day == null || day == space.budgetMonthStartDay) return;
  await controller.setMonthStartDay(space.id, day);
}

/// The days of a month laid out as on a calendar: one touch chooses.
class _DayPicker extends StatelessWidget {
  const new({required this.current});

  final int current;

  static const _last = 31;
  static const _perRow = 7;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      contentPadding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
      scrollable: true,
      title: Text(l10n.settingsMonthStart),
      content: SizedBox(
        width: 360,
        child: Column(
          children: [
            for (var first = 1; first <= _last; first += _perRow)
              Row(
                children: [
                  for (var day = first; day < first + _perRow; day++)
                    Expanded(
                      child: day > _last
                          ? const SizedBox.shrink()
                          : _Day(day: day, chosen: day == current),
                    ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
              child: Text(
                l10n.settingsMonthStartHelp,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const new({required this.day, required this.chosen});

  final int day;
  final bool chosen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    void choose() => Navigator.of(context).pop(day);
    return Semantics(
      label: context.l10n.settingsMonthStartDay(day),
      button: true,
      selected: chosen,
      excludeSemantics: true,
      onTap: choose,
      child: AspectRatio(
        aspectRatio: 1,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            shape: const CircleBorder(),
            color: chosen ? scheme.primary : Colors.transparent,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: choose,
              child: Center(
                child: Text(
                  '$day',
                  style: TextStyle(color: chosen ? scheme.onPrimary : null),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
