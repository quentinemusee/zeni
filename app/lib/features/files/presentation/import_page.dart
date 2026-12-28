import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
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
import 'package:zeni/features/files/presentation/import_draft_sliver.dart';
import 'package:zeni/features/files/presentation/import_questions.dart';
import 'package:zeni/features/files/presentation/imports_controller.dart';
import 'package:zeni/features/files/presentation/statement_columns.dart';

/// Brings the operations of a file into an account. The phone asks for the
/// file at once; the page then tells what it brings, and one button adds it.
class ImportPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({required this.accountId, this.file, super.key});

  /// The account that receives the operations.
  final String accountId;

  /// The file, when the user chose it before the account.
  final PickedDocument? file;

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
  _Step _step = const _Nothing();
  String? _fileName;

  /// What the file says, once it is read.
  Statement? _statement;

  /// Made for each comparison with the account, and sent once: after an
  /// attempt that failed, the server may hold an import of this id, and would
  /// answer with it whatever the user changed since.
  String _importId = '';

  /// Whether the server may hold an import whose answer never came: the
  /// account is read again as soon as the server answers.
  bool _maybeDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(switch (widget.file) {
        null => _pick(),
        final file => _open(file),
      }),
    );
  }

  Account? get _account => ref.read(shownAccountProvider(widget.accountId));

  /// The account as soon as it shows: it may have just been made for the
  /// file, or be in a space that has just been opened.
  Future<Account> _waitForAccount() {
    final shown = Completer<Account>();
    final waiting = ref.listenManual(shownAccountProvider(widget.accountId), (
      _,
      account,
    ) {
      if (account != null && !shown.isCompleted) shown.complete(account);
    }, fireImmediately: true);
    return shown.future.whenComplete(waiting.close);
  }

  ReadStatement _readerFor(Account account) => ReadStatement(
    currency: account.balance.currency,
    today: ref.read(clockProvider),
    accountName: account.name,
  );

  void _show(_Step step) => setState(() => _step = step);

  Future<void> _pick() async {
    final picked = await ref.read(documentsProvider).pick();
    if (picked != null && mounted) await _open(picked);
  }

  Future<void> _open(PickedDocument file) async {
    final account = await _waitForAccount();
    if (!mounted) return;
    _statement = null;
    switch (file) {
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
    _importId = const Uuid().v4();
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
    if (answer.isOk && _maybeDone) {
      _maybeDone = false;
      unawaited(ref.read(appSyncProvider.notifier).refresh());
    }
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
    final id = _importId;
    final count = await controller.importLines(id, widget.accountId, draft);
    if (count == null) {
      // The server may have done it all the same, and only its answer got
      // lost: it tells again what the account has before anything is sent
      // again.
      if (mounted && _statement == draft.statement) {
        _maybeDone = true;
        await _follow(draft.statement);
      }
      return;
    }
    if (count == 0) {
      showMessageOn(messenger, l10n.importNothingNew);
    } else {
      showMessageOn(
        messenger,
        l10n.importDone(count),
        action: l10n.undo,
        onAction: () async {
          if (await controller.undo(id)) {
            showMessageOn(messenger, l10n.importUndone);
          }
        },
      );
    }
    if (!mounted) return;
    if (widget.file == null) return closePage(context);
    // The page below asked for the account: the user goes to the one that has
    // the operations.
    AccountRoute(accountId: widget.accountId, $extra: widget.file).go(context);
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
                child: AccountsOfFile(
                  statement: statement,
                  onSelected: (name) => unawaited(_readAccount(name)),
                ),
              ),
            if (account != null)
              ...switch (step) {
                _Nothing() => [
                  SliverToBoxAdapter(
                    child: WhereToFindIt(onChoose: () => unawaited(_pick())),
                  ),
                ],
                _Reading() => const [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: ReadingFile(),
                  ),
                ],
                _Useless(:final problem) => [
                  SliverToBoxAdapter(
                    child: UselessFile(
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
                    child: WhichColumn(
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
                  ImportDraftSliver(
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
