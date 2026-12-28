import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/choose_one.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';
import 'package:zeni/features/files/domain/entities/written_values.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';
import 'package:zeni/features/files/presentation/import_lines_sliver.dart';

/// The name of a [column] of a file, or its number when it has none.
String columnName(AppLocalizations l10n, StatementColumn column) =>
    column.name ?? l10n.importColumnNumber(column.index + 1);

/// The names of the columns [statement] was read in.
String columnsRead(AppLocalizations l10n, Statement statement) {
  final Statement(:table, :layout) = statement;
  final read = {
    layout.day,
    layout.label,
    layout.moneyOut,
    layout.moneyIn,
    layout.fee,
  };
  return [
    for (final column in table.columns)
      if (read.contains(column.index)) columnName(l10n, column),
  ].join(', ');
}

/// Shows how [statement] was read, for the user to set it right, and returns
/// what [reader] then reads.
Future<Statement> checkColumns(
  BuildContext context, {
  required ReadStatement reader,
  required Statement statement,
}) async {
  var read = statement;
  await showSheet<void>(
    context,
    builder: (_) => _Columns(
      reader: reader,
      statement: statement,
      onRead: (statement) => read = statement,
    ),
  );
  return read;
}

class _Columns extends ConsumerStatefulWidget {
  const new({
    required this.reader,
    required this.statement,
    required this.onRead,
  });

  final ReadStatement reader;
  final Statement statement;
  final ValueChanged<Statement> onRead;

  @override
  ConsumerState<_Columns> createState() => _ColumnsState();
}

class _ColumnsState extends ConsumerState<_Columns> {
  /// How many operations show that the file is well read.
  static const _examples = 2;

  late Statement _statement = widget.statement;
  late final bool _hasDoubtfulDays = ReadStatement.hasDoubtfulDays(
    widget.statement,
  );

  StatementTable get _table => _statement.table;
  StatementLayout get _layout => _statement.layout;

  void _read(StatementLayout layout) {
    setState(
      () => _statement = widget.reader.read(
        _table,
        layout,
        account: _statement.account,
      ),
    );
    widget.onRead(_statement);
  }

  StatementColumn? _columnAt(int? index) =>
      _table.columns.where((column) => column.index == index).firstOrNull;

  /// Asks which of [columns] holds what [title] tells.
  Future<void> _choose(
    String title,
    List<StatementColumn> columns,
    int? current,
    StatementLayout Function(int index) change,
  ) async {
    final chosen = await chooseOne<StatementColumn>(
      context,
      title: title,
      options: columns,
      current: _columnAt(current) ?? columns.first,
      label: (column) => columnName(context.l10n, column),
      detail: (column) => column.example,
    );
    if (chosen != null && mounted) _read(change(chosen.index));
  }

  /// Asks for the column of the amounts, or for two of them.
  Future<void> _chooseAmount() async {
    final l10n = context.l10n;
    final columns = _table.of(ColumnKind.amount);
    final chosen = await chooseOne<({StatementColumn? column})>(
      context,
      title: l10n.importColumnAmount,
      options: [
        for (final column in columns) (column: column),
        if (columns.length > 1) (column: null),
      ],
      current: (column: _columnAt(_layout.moneyOut)),
      label: (option) => switch (option.column) {
        final column? => columnName(l10n, column),
        null => l10n.importTwoColumns,
      },
      detail: (option) => option.column?.example,
    );
    if (chosen == null || !mounted) return;
    final (out, into) = switch (chosen.column) {
      final column? => (column, column),
      null => (columns[0], columns[1]),
    };
    _read(_layout.copyWith(moneyOut: out.index, moneyIn: into.index));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final days = _table.of(ColumnKind.day);
    final texts = _table.of(ColumnKind.text);
    final amounts = _table.of(ColumnKind.amount);
    final written = _columnAt(_layout.day)?.example ?? '';
    final day = switch (readDay(written)) {
      final day? => calendarDay(day, isMonthFirst: _layout.isMonthFirst),
      null => null,
    };
    final lines = _statement.lines;
    final today = ref.watch(clockProvider);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            l10n.importColumnsTitle,
            style: theme.textTheme.titleLarge,
          ),
        ),
        // What the choices below change.
        Card(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l10n.importColumnsNothing),
                ),
              for (final line in lines.take(_examples)) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    l10n.formatDay(line.bookedAt, today).capitalized,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                StatementLineTile(line: line),
              ],
            ],
          ),
        ),
        _ColumnTile(
          role: l10n.importColumnDay,
          column: _columnAt(_layout.day),
          onChange: days.length < 2
              ? null
              : () => _choose(
                  l10n.importColumnDay,
                  days,
                  _layout.day,
                  (index) => _layout.copyWith(day: index),
                ),
        ),
        _ColumnTile(
          role: l10n.importColumnLabel,
          column: _columnAt(_layout.label),
          onChange: texts.length < 2
              ? null
              : () => _choose(
                  l10n.importColumnLabel,
                  texts,
                  _layout.label,
                  (index) => _layout.copyWith(label: index),
                ),
        ),
        if (!_layout.hasTwoAmounts)
          _ColumnTile(
            role: l10n.importColumnAmount,
            column: _columnAt(_layout.moneyOut),
            onChange: amounts.length < 2 ? null : _chooseAmount,
          )
        else ...[
          // The same column twice holds both, as one that has signs.
          _ColumnTile(
            role: l10n.importColumnOut,
            column: _columnAt(_layout.moneyOut),
            onChange: () => _choose(
              l10n.importColumnOut,
              amounts,
              _layout.moneyOut,
              (index) => _layout.copyWith(moneyOut: index),
            ),
          ),
          _ColumnTile(
            role: l10n.importColumnIn,
            column: _columnAt(_layout.moneyIn),
            onChange: () => _choose(
              l10n.importColumnIn,
              amounts,
              _layout.moneyIn,
              (index) => _layout.copyWith(moneyIn: index),
            ),
          ),
        ],
        SwitchListTile(
          title: Text(l10n.importReverse),
          subtitle: Text(l10n.importReverseHint),
          value: _layout.isReversed,
          onChanged: (isReversed) =>
              _read(_layout.copyWith(isReversed: isReversed)),
        ),
        if (_hasDoubtfulDays && day != null)
          SwitchListTile(
            title: Text(l10n.importMonthFirst),
            subtitle: Text(
              l10n.importMonthFirstHint(written, l10n.formatDate(dateOf(day))),
            ),
            value: _layout.isMonthFirst,
            onChanged: (isMonthFirst) =>
                _read(_layout.copyWith(isMonthFirst: isMonthFirst)),
          ),
      ],
    );
  }
}

/// What a column holds, which one it is, and one of its cells.
class _ColumnTile extends StatelessWidget {
  const new({required this.role, required this.column, required this.onChange});

  final String role;
  final StatementColumn? column;

  /// Asks for another column; `null` when the file has no other.
  final Future<void> Function()? onChange;

  @override
  Widget build(BuildContext context) {
    final column = this.column;
    final change = onChange;
    return ListTile(
      title: Text(role),
      subtitle: column == null
          ? null
          : Text(
              '${columnName(context.l10n, column)} · ${column.example}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: change == null ? null : const Icon(Icons.edit_outlined),
      onTap: change == null ? null : () => unawaited(change()),
    );
  }
}
