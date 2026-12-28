import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/presentation/import_lines_sliver.dart';

/// Which lines of the file show.
enum _Shown { fresh, known, skipped }

/// What the file brings: how many operations, the balance they lead to, then
/// each line.
class ImportDraftSliver extends StatefulWidget {
  /// Creates the sliver.
  const new({
    required this.account,
    required this.draft,
    required this.fileTile,
    required this.balanceTile,
    required this.onReverse,
    required this.onToggle,
    super.key,
  });

  /// The account that receives the operations.
  final Account account;

  /// What the file brings, and what is kept of it.
  final ImportDraft draft;

  /// The file, and how it was read.
  final Widget fileTile;

  /// The balance of the account after the import.
  final Widget balanceTile;

  /// Reads the amounts with the other sign.
  final VoidCallback onReverse;

  /// Adds a line, or leaves it out.
  final ValueChanged<StatementLine> onToggle;

  @override
  State<ImportDraftSliver> createState() => _ImportDraftSliverState();
}

class _ImportDraftSliverState extends State<ImportDraftSliver> {
  late final List<StatementLine> _fresh = [
    for (final line in widget.draft.statement.lines)
      if (!widget.draft.isKnown(line)) line,
  ];
  late final List<StatementLine> _known = [
    for (final line in widget.draft.statement.lines)
      if (widget.draft.isKnown(line)) line,
  ];
  late _Shown _shown = _fresh.isEmpty ? _Shown.known : _Shown.fresh;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final draft = widget.draft;
    final Statement(:firstDay, :lastDay, :skipped, :mostlyBringsMoney) =
        draft.statement;
    final filters = [
      if (_fresh.isNotEmpty)
        (_Shown.fresh, l10n.importFilterNew(_fresh.length)),
      if (_known.isNotEmpty)
        (_Shown.known, l10n.importFilterKnown(_known.length)),
      if (skipped.isNotEmpty)
        (_Shown.skipped, l10n.importFilterSkipped(skipped.length)),
    ];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fresh.isEmpty
                            ? l10n.importNothingNew
                            : l10n.importNew(_fresh.length),
                        style: theme.textTheme.headlineSmall,
                      ),
                      Text(
                        firstDay == lastDay
                            ? l10n.importPeriodDay(
                                widget.account.name,
                                l10n.formatDate(firstDay),
                              )
                            : l10n.importPeriod(
                                widget.account.name,
                                l10n.formatDate(firstDay),
                                l10n.formatDate(lastDay),
                              ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (mostlyBringsMoney)
                _MaybeReversed(onReverse: widget.onReverse),
              widget.fileTile,
              if (draft.added.isNotEmpty) widget.balanceTile,
              if (filters.length > 1)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final (shown, label) in filters)
                        ChoiceChip(
                          label: Text(label),
                          selected: _shown == shown,
                          onSelected: (_) => setState(() => _shown = shown),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        switch (_shown) {
          _Shown.fresh || _Shown.known => ImportLinesSliver(
            draft: draft,
            lines: _shown == _Shown.fresh ? _fresh : _known,
            onToggle: widget.onToggle,
          ),
          _Shown.skipped => SliverList.builder(
            itemCount: skipped.length,
            itemBuilder: (context, index) => ListTile(
              title: Text(
                skipped[index].text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(_reasonOf(l10n, skipped[index].reason)),
            ),
          ),
        },
      ],
    );
  }

  static String _reasonOf(AppLocalizations l10n, SkipReason reason) =>
      switch (reason) {
        SkipReason.noDay => l10n.importSkipDay,
        SkipReason.noAmount => l10n.importSkipAmount,
        SkipReason.noLabel => l10n.importSkipLabel,
        SkipReason.balance => l10n.importSkipBalance,
        SkipReason.otherCurrency => l10n.importSkipCurrency,
        SkipReason.notBooked => l10n.importSkipNotBooked,
        SkipReason.shifted => l10n.importSkipShifted,
        SkipReason.farDay => l10n.importSkipFarDay,
      };
}

/// Tells that the file may write what is spent without a sign.
class _MaybeReversed extends StatelessWidget {
  const new({required this.onReverse});

  final VoidCallback onReverse;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.importMostlyMoneyIn,
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: onReverse,
                child: Text(l10n.importReverse),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
