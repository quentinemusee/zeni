import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';
import 'package:zeni/features/files/presentation/statement_columns.dart';

/// How to get the file of a bank, for who does not have it yet.
class WhereToFindIt extends StatelessWidget {
  /// Creates the help.
  const new({required this.onChoose, super.key});

  /// Asks the phone for a file.
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, text) in [
            (Icons.language, l10n.importHelpDownload),
            (Icons.table_rows_outlined, l10n.importHelpFormat),
            (Icons.done_all, l10n.importHelpChoose),
          ])
            ListTile(
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              leading: Icon(icon),
              title: Text(text),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onChoose, child: Text(l10n.importChoose)),
        ],
      ),
    );
  }
}

/// Tells that a file is being read.
class ReadingFile extends StatelessWidget {
  /// Creates the message.
  const new({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          const CircularProgressIndicator(),
          Text(context.l10n.importReading),
        ],
      ),
    ),
  );
}

/// Why the file brings nothing, and what to do.
class UselessFile extends StatelessWidget {
  /// Creates the message.
  const new({required this.problem, required this.onChoose, super.key});

  /// What is wrong with the file.
  final FileProblem problem;

  /// Asks the phone for another file.
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (title, text) = switch (problem) {
      FileProblem.notCsv => (l10n.importNotCsv, l10n.importNotCsvHelp),
      FileProblem.noOperation => (
        l10n.importNoOperation,
        l10n.importNoOperationHelp,
      ),
      FileProblem.tooLong => (l10n.importTooLong, l10n.importTooLongHelp),
      FileProblem.unreadable => (
        l10n.importUnreadable,
        l10n.importUnreadableHelp,
      ),
    };
    return Semantics(
      liveRegion: true,
      child: EmptyState(
        icon: Icons.find_in_page_outlined,
        title: title,
        text: text,
        action: l10n.importChooseOther,
        onAction: onChoose,
      ),
    );
  }
}

/// The accounts of a file that holds several, side by side.
class AccountsOfFile extends StatelessWidget {
  /// Creates the row.
  const new({required this.statement, required this.onSelected, super.key});

  /// What the file says of one of them.
  final Statement statement;

  /// Shows the account of a name.
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Row(
      spacing: 8,
      children: [
        for (final name in statement.accounts)
          ChoiceChip(
            label: Text(name),
            selected: name == statement.account,
            onSelected: (_) => onSelected(name),
          ),
      ],
    ),
  );
}

/// Asks which column holds what the file does not tell by itself.
class WhichColumn extends StatelessWidget {
  /// Creates the question.
  const new({
    required this.kind,
    required this.columns,
    required this.onChosen,
    super.key,
  });

  /// What the column holds.
  final ColumnKind kind;

  /// The columns that may hold it.
  final List<StatementColumn> columns;

  /// Goes on with the index of a column.
  final ValueChanged<int> onChosen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Semantics(
            header: true,
            liveRegion: true,
            child: Text(
              kind == ColumnKind.amount
                  ? l10n.importAskAmount
                  : l10n.importAskLabel,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
        ),
        for (final column in columns)
          ListTile(
            title: Text(columnName(l10n, column)),
            subtitle: Text(
              column.example,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onChosen(column.index),
          ),
      ],
    );
  }
}
