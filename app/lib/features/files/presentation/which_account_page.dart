import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';
import 'package:zeni/features/files/presentation/import_questions.dart';
import 'package:zeni/features/files/presentation/imports_providers.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/presentation/show_space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Asks which account a file is for, when the user starts from the file:
/// another app opens it with Zeni, or they add an account with it.
class WhichAccountPage extends ConsumerStatefulWidget {
  /// Creates the page.
  const new({this.file, super.key});

  /// The file; without one, the phone asks for it.
  final PickedDocument? file;

  @override
  ConsumerState<WhichAccountPage> createState() => _WhichAccountPageState();
}

class _WhichAccountPageState extends ConsumerState<WhichAccountPage> {
  late PickedDocument? _file = widget.file;

  @override
  void initState() {
    super.initState();
    if (_file == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_pick()));
    }
  }

  Future<void> _pick() async {
    final picked = await ref.read(documentsProvider).pick();
    if (picked != null && mounted) setState(() => _file = picked);
  }

  void _pickAgain() => unawaited(_pick());

  /// Goes on with the import above this page, for who chose the wrong account.
  void _import(String accountId) => unawaited(
    ImportIntoRoute(accountId: accountId, $extra: _file).push<void>(context),
  );

  Future<void> _choose(Account account) async {
    if (ReadOnly.refuses(context)) return;
    final container = ProviderScope.containerOf(context, listen: false);
    final isShown = await showSpace(container, account.spaceId);
    if (isShown && mounted) _import(account.id);
  }

  Future<void> _create() async {
    if (ReadOnly.refuses(context)) return;
    final id = await const ManualAccountRoute().push<String>(context);
    if (id != null && mounted) _import(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.importTitle)),
      body: switch (_file) {
        null => _scrolled([WhereToFindIt(onChoose: _pickAgain)]),
        UnreadDocument(:final isTooBig) => _useless(
          isTooBig ? FileProblem.tooLong : FileProblem.unreadable,
        ),
        final ReadDocument file => _found(file),
      },
    );
  }

  Widget _scrolled(List<Widget> children) => ListView(
    padding: const EdgeInsets.only(bottom: 24).aboveNavigationBar(context),
    children: children,
  );

  Widget _useless(FileProblem problem) =>
      _scrolled([UselessFile(problem: problem, onChoose: _pickAgain)]);

  Widget _found(ReadDocument file) {
    final l10n = context.l10n;
    final match = ref.watch(fileMatchProvider(file)).value;
    final canImport = ref.watch(lastImportsProvider).value != null;
    if (!canImport) {
      // Only a sync that worked tells what the server can do: the cache is
      // also empty after an update of the app.
      return switch (ref.watch(appSyncProvider)) {
        SyncStatus(running: false, :final failure?) => _scrolled([
          EmptyState(
            icon: Icons.cloud_off_outlined,
            title: l10n.importNotReady,
            text: l10n.failureMessage(failure),
            action: l10n.retry,
            onAction: () =>
                unawaited(ref.read(appSyncProvider.notifier).refresh()),
          ),
        ]),
        SyncStatus(failure: null, lastSuccess: _?) => _scrolled([
          EmptyState(
            icon: Icons.update,
            title: l10n.importNotYet,
            text: l10n.importNotYetHelp,
          ),
        ]),
        _ => const ReadingFile(),
      };
    }
    if (match == null) return const ReadingFile();
    if (match.problem case final problem?) return _useless(problem);
    final theme = Theme.of(context);
    return _scrolled([
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                l10n.importAskAccount,
                style: theme.textTheme.headlineSmall,
              ),
            ),
            if (file.name case final name?)
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
      for (final (:account, :known) in match.accounts)
        ListTile(
          leading: Icon(account.kind.icon),
          title: Text(
            account.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: switch (_whereIs(account)) {
            _ when known > 0 => Text(l10n.importAccountKnown(known)),
            '' => null,
            final place => Text(place),
          },
          trailing: const Icon(Icons.chevron_right),
          onTap: () => unawaited(_choose(account)),
        ),
      ListTile(
        leading: const Icon(Icons.add),
        title: Text(l10n.importNewAccount),
        subtitle: Text(l10n.importNewAccountHint),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(_create()),
      ),
    ]);
  }

  /// What tells [account] from the others: whose it is, then its bank.
  String _whereIs(Account account) {
    final spaces = ref.watch(spacesProvider).value ?? [];
    return [
      if (spaces.length > 1)
        for (final space in spaces)
          if (space.id == account.spaceId) spaceLabel(context.l10n, space),
      ?account.institutionName,
      ?account.ibanEnd,
    ].join(' · ');
  }
}
