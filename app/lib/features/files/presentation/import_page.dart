import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/choose_one.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/closes_when_gone.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/phone_bars.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';
import 'package:zeni/features/files/presentation/import_lines_sliver.dart';
import 'package:zeni/features/files/presentation/imports_controller.dart';
import 'package:zeni/features/files/presentation/statement_columns.dart';

/// Brings the operations of a file into an account. The phone asks for the
/// file at once; the page then tells what it brings, and one button adds it.
class ImportPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({required this.accountId, super.key});

  /// The account that receives the operations.
  final String accountId;

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

/// Where the import stands.
sealed class _Step {
  const new();
}

/// No file is chosen yet.
class _Nothing extends _Step {
  const new();
}

/// The file is being read, then compared with the account.
class _Reading extends _Step {
  const new();
}

/// The file brings nothing.
class _Useless extends _Step {
  const new(this.problem);

  final FileProblem problem;
}

/// The file does not tell by itself which column holds its amounts, or its
/// labels.
class _Unclear extends _Step {
  const new(this.kind);

  final ColumnKind kind;
}

/// The server did not tell what the account has.
class _Unanswered extends _Step {
  const new(this.failure);

  final Failure failure;
}

/// Everything is known: what the file brings, and what the user keeps of it.
class _Ready extends _Step {
  const new(this.draft);

  final ImportDraft draft;
}

class _ImportPageState extends ConsumerState<ImportPage> {
  /// Made once: the server never brings the same import in twice, even when
  /// the app missed its answer.
  final String _importId = const Uuid().v4();

  _Step _step = const _Nothing();
  String? _fileName;

  /// What the file says, once it is read.
  Statement? _statement;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_pick()));
  }

  Account? get _account => ref.read(shownAccountProvider(widget.accountId));

  ReadStatement _readerFor(Account account) => ReadStatement(
    currency: account.balance.currency,
    today: ref.read(clockProvider),
    accountName: account.name,
  );

  void _show(_Step step) => setState(() => _step = step);

  Future<void> _pick() async {
    final picked = await ref.read(documentsProvider).pick();
    final account = _account;
    if (!mounted || picked == null || account == null) return;
    _statement = null;
    switch (picked) {
      case UnreadDocument(:final isTooBig):
        _show(
          _Useless(isTooBig ? FileProblem.tooLong : FileProblem.unreadable),
        );
      case ReadDocument(:final bytes, :final name):
        _fileName = name;
        _show(const _Reading());
        // The page tells that it reads before reading keeps it busy.
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
        switch (_readerFor(account)(bytes)) {
          case StatementUnreadable(:final problem):
            _show(_Useless(problem));
          case StatementRead(:final statement):
            await _follow(statement);
        }
    }
  }

  /// Goes on with [statement]: asks for the column it lacks, or compares it
  /// with the account.
  Future<void> _follow(Statement statement) async {
    _statement = statement;
    final missing = statement.layout.missing;
    if (missing != null && statement.table.of(missing).isNotEmpty) {
      return _show(_Unclear(missing));
    }
    if (statement.lines.isEmpty) {
      return _show(const _Useless(FileProblem.noOperation));
    }
    if (statement.lines.length > ReadStatement.maxLines) {
      return _show(const _Useless(FileProblem.tooLong));
    }
    _show(const _Reading());
    final answer = await ref
        .read(importsControllerProvider.notifier)
        .preview(widget.accountId, statement.lines);
    // Another file, or another account of this one, may be there since.
    if (!mounted || _statement != statement) return;
    _show(switch (answer) {
      Ok(value: final preview) => _Ready(
        ImportDraft(statement: statement, preview: preview),
      ),
      Err(:final failure) => _Unanswered(failure),
    });
  }

  /// Reads the file again with [layout].
  Future<void> _readWith(StatementLayout layout) async {
    final (account, statement) = (_account, _statement);
    if (account == null || statement == null) return;
    await _follow(
      _readerFor(account)
          .read(statement.table, layout, account: statement.account),
    );
  }

  Future<void> _readAccount(String name) async {
    final (account, statement) = (_account, _statement);
    if (account == null || statement == null) return;
    await _follow(
      _readerFor(account)
          .read(statement.table, statement.layout, account: name),
    );
  }

  Future<void> _checkColumns() async {
    final (account, statement) = (_account, _statement);
    if (account == null || statement == null) return;
    final checked = await checkColumns(
      context,
      reader: _readerFor(account),
      statement: statement,
    );
    if (mounted && checked != statement) await _follow(checked);
  }

  Future<void> _chooseBalance(ImportDraft draft) async {
    final l10n = context.l10n;
    final chosen = await chooseOne<({BalanceSource source, Money? amount})>(
      context,
      title: l10n.importBalance,
      options: [
        if (draft.statedBalance case final stated?)
          (source: BalanceSource.file, amount: stated.amount),
        (source: BalanceSource.computed, amount: draft.computedBalance),
        if (draft.balanceSource == BalanceSource.typed)
          (source: BalanceSource.typed, amount: draft.balance),
        (source: BalanceSource.typed, amount: null),
      ],
      current: (source: draft.balanceSource, amount: draft.balance),
      label: (option) => switch (option.amount) {
        final amount? => context.money(amount),
        null => l10n.importBalanceOther,
      },
      detail: (option) =>
          option.amount == null ? null : _sourceOf(l10n, draft, option.source),
    );
    if (chosen == null || !mounted) return;
    if (chosen.amount != null) {
      return _show(_Ready(draft.withBalance(chosen.source)));
    }
    final currency = draft.preview.balance.currency;
    final text = await askText(
      context,
      title: l10n.importBalance,
      label: l10n.importColumnAmount,
      action: l10n.apply,
      keyboard: const TextInputType.numberWithOptions(
        signed: true,
        decimal: true,
      ),
      unit: currency.code,
      check: (text) => Money.tryParse(text, currency) == null
          ? l10n.fieldInvalidAmount
          : null,
    );
    if (text == null || !mounted) return;
    _show(
      _Ready(
        draft.withBalance(
          BalanceSource.typed,
          typed: Money.tryParse(text, currency),
        ),
      ),
    );
  }

  static String _sourceOf(
    AppLocalizations l10n,
    ImportDraft draft,
    BalanceSource source,
  ) => switch (source) {
    BalanceSource.file => l10n.importBalanceFile(
      l10n.formatDate(draft.statedBalance!.date),
    ),
    BalanceSource.computed
        when draft.computedBalance == draft.preview.balance =>
      l10n.importBalanceSame,
    BalanceSource.computed => l10n.importBalanceMoved,
    BalanceSource.typed => l10n.importBalanceTyped,
  };

  Future<void> _add(ImportDraft draft) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(importsControllerProvider.notifier);
    final count = await controller.importLines(
      _importId,
      widget.accountId,
      draft,
    );
    if (count == null) return;
    if (count == 0) {
      showMessageOn(messenger, l10n.importNothingNew);
    } else {
      showMessageOn(
        messenger,
        l10n.importDone(count),
        action: l10n.undo,
        onAction: () async {
          if (await controller.undo(_importId)) {
            showMessageOn(messenger, l10n.importUndone);
          }
        },
      );
    }
    if (mounted) closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final account = ref.watch(shownAccountProvider(widget.accountId));
    final statement = _statement;
    final step = _step;
    return ClosesWhenGone(
      exists: account == null && ref.watch(accountsProvider).isLoading
          ? null
          : account != null,
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.importTitle),
          actions: [
            if (step is _Ready)
              IconButton(
                tooltip: l10n.importChooseOther,
                icon: const Icon(Icons.folder_open_outlined),
                onPressed: () => unawaited(_pick()),
              ),
          ],
        ),
        body: CustomScrollView(
          slivers: [
            if (statement != null && statement.accounts.length > 1)
              SliverToBoxAdapter(
                child: _AccountsOfFile(
                  statement: statement,
                  onSelected: (name) => unawaited(_readAccount(name)),
                ),
              ),
            if (account != null)
              ...switch (step) {
                _Nothing() => [
                  SliverToBoxAdapter(
                    child: _WhereToFindIt(onChoose: () => unawaited(_pick())),
                  ),
                ],
                _Reading() => [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _Progress(label: l10n.importReading),
                  ),
                ],
                _Useless(:final problem) => [
                  SliverToBoxAdapter(
                    child: _Problem(
                      problem: problem,
                      onChoose: () => unawaited(_pick()),
                    ),
                  ),
                  // Other columns may tell more.
                  if (statement != null)
                    SliverToBoxAdapter(child: _fileTile(statement)),
                ],
                _Unclear(:final kind) => [
                  SliverToBoxAdapter(
                    child: _WhichColumn(
                      kind: kind,
                      columns: statement!.table.of(kind),
                      onChosen: (index) => unawaited(
                        _readWith(
                          kind == ColumnKind.amount
                              ? statement.layout.copyWith(
                                  moneyOut: index,
                                  moneyIn: index,
                                )
                              : statement.layout.copyWith(label: index),
                        ),
                      ),
                    ),
                  ),
                ],
                _Unanswered(:final failure) => [
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: l10n.importUnanswered,
                      text: l10n.failureMessage(failure),
                      action: l10n.retry,
                      onAction: () => unawaited(_follow(statement!)),
                    ),
                  ),
                ],
                _Ready(:final draft) => [
                  _DraftSliver(
                    // Another file starts from its new operations.
                    key: ObjectKey(draft.preview),
                    account: account,
                    draft: draft,
                    fileTile: _fileTile(draft.statement),
                    balanceTile: _balanceTile(draft),
                    onReverse: () => unawaited(
                      _readWith(
                        draft.statement.layout.copyWith(
                          isReversed: !draft.statement.layout.isReversed,
                        ),
                      ),
                    ),
                    onToggle: (line) => _show(_Ready(draft.toggle(line))),
                  ),
                ],
              },
            SliverPadding(
              padding: const EdgeInsets.only(bottom: 24)
                  .aboveNavigationBar(context),
            ),
          ],
        ),
        bottomNavigationBar: switch (step) {
          _Ready(:final draft) when draft.added.isNotEmpty => _AddBar(
            count: draft.added.length,
            onAdd: () => _add(draft),
          ),
          _ => null,
        },
      ),
    );
  }

  /// The file and how it was read; a tap sets it right.
  Widget _fileTile(Statement statement) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    leading: const Icon(Icons.description_outlined),
    title: Text(
      _fileName ?? context.l10n.importFile,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      context.l10n.importColumns(columnsRead(context.l10n, statement)),
    ),
    trailing: const Icon(Icons.edit_outlined),
    onTap: () => unawaited(_checkColumns()),
  );

  /// The balance of the account after the import, and where it comes from.
  Widget _balanceTile(ImportDraft draft) => ActionTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    leading: const Icon(Icons.account_balance_wallet_outlined),
    title: Text(context.l10n.importBalance),
    subtitle: Text(_sourceOf(context.l10n, draft, draft.balanceSource)),
    trailing: Text(
      context.money(draft.balance),
      style: Theme.of(context).textTheme.bodyLarge
          ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    ),
    onTap: () => unawaited(_chooseBalance(draft)),
  );
}

/// The button that ends the import, always at hand below the lines.
class _AddBar extends StatelessWidget {
  const new({required this.count, required this.onAdd});

  final int count;
  final Future<void> Function() onAdd;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainer;
    return PhoneBars(
      behindButtons: color,
      child: Material(
        color: color,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: SaveButton(
              label: context.l10n.importAdd(count),
              onPressed: onAdd,
            ),
          ),
        ),
      ),
    );
  }
}

/// The accounts of a file that holds several, side by side.
class _AccountsOfFile extends StatelessWidget {
  const new({required this.statement, required this.onSelected});

  final Statement statement;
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

/// How to get the file of a bank, for who does not have it yet.
class _WhereToFindIt extends StatelessWidget {
  const new({required this.onChoose});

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

class _Progress extends StatelessWidget {
  const new({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: 16,
      children: [const CircularProgressIndicator(), Text(label)],
    ),
  );
}

/// Why the file brings nothing, and what to do.
class _Problem extends StatelessWidget {
  const new({required this.problem, required this.onChoose});

  final FileProblem problem;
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

/// Asks which column holds what the file does not tell by itself.
class _WhichColumn extends StatelessWidget {
  const new({
    required this.kind,
    required this.columns,
    required this.onChosen,
  });

  final ColumnKind kind;
  final List<StatementColumn> columns;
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

/// Which lines of the file show.
enum _Shown { fresh, known, skipped }

/// What the file brings: how many operations, the balance they lead to, then
/// each line.
class _DraftSliver extends StatefulWidget {
  const new({
    required this.account,
    required this.draft,
    required this.fileTile,
    required this.balanceTile,
    required this.onReverse,
    required this.onToggle,
    super.key,
  });

  final Account account;
  final ImportDraft draft;
  final Widget fileTile;
  final Widget balanceTile;
  final VoidCallback onReverse;
  final ValueChanged<StatementLine> onToggle;

  @override
  State<_DraftSliver> createState() => _DraftSliverState();
}

class _DraftSliverState extends State<_DraftSliver> {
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
    final Statement(:firstDay, :lastDay, :skipped, :onlyBringsMoney) =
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
              if (onlyBringsMoney) _MaybeReversed(onReverse: widget.onReverse),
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
        SkipReason.otherCurrency => l10n.importSkipCurrency,
        SkipReason.notBooked => l10n.importSkipNotBooked,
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
              l10n.importOnlyMoneyIn,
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
