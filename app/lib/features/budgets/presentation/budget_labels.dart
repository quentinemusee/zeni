import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';

/// How a spending pace shows: always a color with an icon and a text.
extension BudgetStatusLabels on BudgetStatus {
  /// The color of the stroke.
  Color color(ZeniColors colors) => switch (this) {
    BudgetStatus.onTrack => colors.jade,
    BudgetStatus.ahead => colors.amber,
    BudgetStatus.over => colors.vermilion,
  };

  /// The icon beside the text.
  IconData get icon => switch (this) {
    BudgetStatus.onTrack => Icons.check_circle_outline,
    BudgetStatus.ahead => Icons.speed,
    BudgetStatus.over => Icons.error_outline,
  };

  /// What it means.
  String label(AppLocalizations l10n) => switch (this) {
    BudgetStatus.onTrack => l10n.ringOnTrack,
    BudgetStatus.ahead => l10n.ringAhead,
    BudgetStatus.over => l10n.ringOver,
  };
}
