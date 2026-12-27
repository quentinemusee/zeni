import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';

/// The parts of a budget from which the user is told, turned on and off with
/// a touch.
class ThresholdPicker extends StatelessWidget {
  /// Creates the picker.
  const new({
    required this.percents,
    required this.onChanged,
    this.budgeted,
    super.key,
  });

  /// What is chosen.
  final List<int> percents;

  /// Called with the threshold the user turns on or off.
  final void Function(int percent, {required bool on}) onChanged;

  /// What the budget has, to tell how much each part is.
  final Money? budgeted;

  /// The ones always there to choose.
  static const _usual = [50, 80, 100, 120];

  Future<void> _addAnother(BuildContext context) async {
    final l10n = context.l10n;
    final text = await askText(
      context,
      title: l10n.alertsOtherPercent,
      label: l10n.alertsPercentLabel,
      keyboard: TextInputType.number,
      unit: '%',
      check: (text) => AlertSettings.parsePercent(text) == null
          ? l10n.alertsPercentInvalid
          : null,
    );
    final percent = AlertSettings.parsePercent(text ?? '');
    if (percent != null) onChanged(percent, on: true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final budgeted = this.budgeted;
    final offered = {..._usual, ...percents}.toList()..sort();
    final isFull = percents.length >= AlertSettings.maxThresholds;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final percent in offered)
          FilterChip(
            label: Text(
              [
                l10n.percent(percent),
                if (budgeted != null)
                  context.roundMoney(
                    Money(budgeted.cents * percent ~/ 100, budgeted.currency),
                  ),
              ].join(' · '),
            ),
            selected: percents.contains(percent),
            onSelected: isFull && !percents.contains(percent)
                ? null
                : (on) => onChanged(percent, on: on),
          ),
        ActionChip(
          label: Text(l10n.alertsOther),
          onPressed: isFull ? null : () => unawaited(_addAnother(context)),
        ),
      ],
    );
  }
}
