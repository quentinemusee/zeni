import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';

/// Lets the user choose a day of the month, [current] so far; [help] tells
/// what the choice changes. `null` when they give up.
Future<int?> chooseDay(
  BuildContext context, {
  required String title,
  required String help,
  required int current,
}) => showDialog<int>(
  context: context,
  builder: (_) => _DayPicker(title: title, help: help, current: current),
);

/// The days of a month laid out as on a calendar: one touch chooses.
class _DayPicker extends StatelessWidget {
  const new({required this.title, required this.help, required this.current});

  final String title;
  final String help;
  final int current;

  static const _last = 31;
  static const _perRow = 7;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      contentPadding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
      scrollable: true,
      title: Text(title),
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
                help,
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
    return Semantics(
      label: context.l10n.settingsMonthStartDay(day),
      button: true,
      selected: chosen,
      child: AspectRatio(
        aspectRatio: 1,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            shape: const CircleBorder(),
            color: chosen ? scheme.primary : Colors.transparent,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.of(context).pop(day),
              child: ExcludeSemantics(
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
      ),
    );
  }
}
