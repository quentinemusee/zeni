import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';
import 'package:zeni/features/transactions/domain/entities/readable_label.dart';

/// Lines of a file, by day, newest first. A tap adds one to the import, or
/// leaves it out.
class ImportLinesSliver extends ConsumerStatefulWidget {
  /// Creates the list of the [lines] of [draft].
  const new({
    required this.draft,
    required this.lines,
    required this.onToggle,
    super.key,
  });

  /// The import, which tells the lines it adds.
  final ImportDraft draft;

  /// The lines shown. The list is laid out again only when it is another
  /// object.
  final List<StatementLine> lines;

  /// Adds a line, or leaves it out.
  final ValueChanged<StatementLine> onToggle;

  @override
  ConsumerState<ImportLinesSliver> createState() => _ImportLinesSliverState();
}

sealed class _Row {
  const new();
}

class _DayRow extends _Row {
  const new(this.day);

  final DateTime day;
}

class _LineRow extends _Row {
  const new(this.line);

  final StatementLine line;
}

class _ImportLinesSliverState extends ConsumerState<ImportLinesSliver> {
  late List<_Row> _rows = _layOut();

  @override
  void didUpdateWidget(ImportLinesSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.lines, widget.lines)) _rows = _layOut();
  }

  List<_Row> _layOut() {
    final days = <DateTime, List<StatementLine>>{};
    for (final line in widget.lines) {
      (days[line.bookedAt] ??= []).add(line);
    }
    return [
      for (final day in days.keys.toList()..sort((a, b) => b.compareTo(a))) ...[
        _DayRow(day),
        for (final line in days[day]!) _LineRow(line),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(clockProvider);
    return SliverList.builder(
      itemCount: _rows.length,
      itemBuilder: (context, index) => switch (_rows[index]) {
        _DayRow(:final day) => _DayHeader(
          title: context.l10n.formatDay(day, today).capitalized,
        ),
        _LineRow(:final line) => StatementLineTile(
          key: ValueKey(line.number),
          line: line,
          isAdded: widget.draft.isAdded(line),
          onToggle: () => widget.onToggle(line),
        ),
      },
    );
  }
}

class _DayHeader extends StatelessWidget {
  const new({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// An operation read in a file: its name as Zeni shows it, and what the bank
/// wrote.
class StatementLineTile extends StatelessWidget {
  /// Creates the tile.
  const new({
    required this.line,
    this.isAdded = true,
    this.onToggle,
    super.key,
  });

  /// The operation.
  final StatementLine line;

  /// Whether the import adds it.
  final bool isAdded;

  /// Adds it, or leaves it out; `null` when the tile only shows it.
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final toggle = onToggle;
    final StatementLine(:label, :counterparty, :amount) = line;
    final name = readableLabel(label, counterparty: counterparty);
    // One stop for a screen reader, which tells whether it is ticked.
    return MergeSemantics(
      child: ActionTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        // The whole tile answers: the box only takes the place of an icon.
        leading: toggle == null
            ? null
            : SizedBox.square(
                dimension: 24,
                child: Checkbox(value: isAdded, onChanged: (_) => toggle()),
              ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        // Not the same words twice.
        subtitle: foldText(name) == foldText(label)
            ? null
            : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Text(
          context.money(amount, signed: true),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: !isAdded
                ? scheme.onSurfaceVariant
                : amount.isNegative
                ? scheme.onSurface
                : context.zeniColors.income,
          ),
        ),
        onTap: toggle,
      ),
    );
  }
}
