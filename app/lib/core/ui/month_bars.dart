import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/zeni_colors.dart';

/// A month of a [MonthBars].
@immutable
class MonthBar {
  /// Creates a month.
  const new({
    required this.label,
    required this.value,
    required this.semanticLabel,
    this.selected = false,
    this.faded = false,
  });

  /// The short name of the month.
  final String label;

  /// What the bar measures.
  final int value;

  /// What the bar tells, for screen readers.
  final String semanticLabel;

  /// Whether the month is shown below.
  final bool selected;

  /// Whether the month says less than the others: it is not over, or only
  /// known in part.
  final bool faded;
}

/// The months side by side: a chart to compare them, and the way to choose
/// the one to look at. The latest month is on the right; older ones scroll
/// in.
class MonthBars extends StatelessWidget {
  /// Creates the chart of [months], oldest first.
  const new({required this.months, required this.onTap, this.level, super.key});

  /// The months, oldest first.
  final List<MonthBar> months;

  /// What a usual month measures: a line across the bars, when given.
  final int? level;

  /// Chooses the month at an index of [months].
  final ValueChanged<int> onTap;

  static const _width = 52.0;
  static const _barHeight = 56.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.zeniColors;
    final highest = months.fold(
      max(1, level ?? 0),
      (top, month) => max(top, month.value),
    );
    final labelHeight = MediaQuery.textScalerOf(context).scale(16) + 8;
    return SizedBox(
      height: _barHeight + labelHeight + 8,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemExtent: _width,
        itemCount: months.length,
        itemBuilder: (context, position) {
          final index = months.length - 1 - position;
          final month = months[index];
          final height = month.value <= 0
              ? 2.0
              : max(4, _barHeight * month.value / highest).toDouble();
          final color = month.selected ? colors.jade : colors.track;
          final bar = Semantics(
            button: true,
            selected: month.selected,
            label: month.semanticLabel,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onTap(index),
              child: ExcludeSemantics(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 250),
                      width: 20,
                      height: height,
                      decoration: BoxDecoration(
                        color: month.faded
                            ? color.withValues(alpha: 0.45)
                            : color,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      height: labelHeight,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: month.selected
                            ? theme.colorScheme.primaryContainer
                            : null,
                      ),
                      child: Text(
                        month.label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: month.selected
                              ? theme.colorScheme.onPrimaryContainer
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                ),
              ),
            ),
          );
          final level = this.level;
          if (level == null || level <= 0) return bar;
          return Stack(
            children: [
              bar,
              // The level goes on from a month to the next.
              Positioned(
                left: 0,
                right: 0,
                bottom: labelHeight + 8 + _barHeight * level / highest,
                child: IgnorePointer(
                  child: Container(
                    height: 1,
                    color: colors.ink.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
