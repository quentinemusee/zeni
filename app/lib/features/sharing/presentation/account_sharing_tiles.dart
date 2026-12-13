import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// The label of a visibility level; null is hidden.
String visibilityLabel(AppLocalizations l10n, AccountVisibility? level) =>
    switch (level) {
      null => l10n.visibilityHidden,
      AccountVisibility.balance => l10n.visibilityBalance,
      AccountVisibility.full => l10n.visibilityFull,
    };

/// The sharing actions on [account], for the account sheet: what each
/// shared space sees of a personal account, and moving it to a space.
/// Each closes the sheet through [close] first.
class AccountSharingTiles extends ConsumerWidget {
  /// Creates the tiles.
  const new({required this.account, required this.close, super.key});

  /// The account.
  final Account account;

  /// Closes the sheet.
  final VoidCallback close;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    final personal = ref.watch(personalSpaceProvider).value;
    final visibilities =
        ref.watch(accountVisibilitiesProvider).value ??
        const <AccountVisibilityKey, AccountVisibility>{};
    final ownConnections = {
      ...?ref.watch(bankConnectionsProvider).value?.map((c) => c.id),
    };
    final shared = [
      for (final s in spaces)
        if (!s.isPersonal) s,
    ];
    final isMine = personal != null && account.spaceId == personal.id;
    final mySpaces = {for (final s in spaces) s.id};
    final movable = account.connectionId == null
        ? mySpaces.contains(account.spaceId)
        : ownConnections.contains(account.connectionId);
    final targets = [
      for (final s in spaces)
        if (s.id != account.spaceId) s,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (isMine)
          for (final space in shared)
            ListTile(
              leading: const Icon(Icons.visibility_outlined),
              title: Text(l10n.accountShownIn(spaceLabel(l10n, space))),
              subtitle: Text(
                visibilityLabel(
                  l10n,
                  visibilities[(accountId: account.id, spaceId: space.id)],
                ),
              ),
              onTap: () async {
                close();
                await _pickVisibility(
                  context,
                  ref,
                  space,
                  visibilities[(accountId: account.id, spaceId: space.id)],
                );
              },
            ),
        if (movable && targets.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.drive_file_move_outline),
            title: Text(l10n.accountMove),
            subtitle: Text(l10n.accountMoveHelp),
            onTap: () async {
              close();
              await _pickSpace(context, ref, targets);
            },
          ),
      ],
    );
  }

  Future<void> _pickVisibility(
    BuildContext context,
    WidgetRef ref,
    Space space,
    AccountVisibility? current,
  ) async {
    final l10n = context.l10n;
    final levels = <AccountVisibility?>[null, ...AccountVisibility.values];
    final picked = await showDialog<({AccountVisibility? level})>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.accountShownIn(spaceLabel(l10n, space))),
        children: [
          for (final level in levels)
            ListTile(
              leading: Icon(
                level == current
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
              ),
              title: Text(visibilityLabel(l10n, level)),
              onTap: () => Navigator.of(dialogContext).pop((level: level)),
            ),
        ],
      ),
    );
    if (picked == null || picked.level == current) return;
    await ref
        .read(sharingControllerProvider.notifier)
        .setVisibility(account.id, space, picked.level);
  }

  Future<void> _pickSpace(
    BuildContext context,
    WidgetRef ref,
    List<Space> targets,
  ) async {
    final l10n = context.l10n;
    final picked = await showDialog<Space>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.accountMove),
        children: [
          for (final space in targets)
            ListTile(
              title: Text(spaceLabel(l10n, space)),
              onTap: () => Navigator.of(dialogContext).pop(space),
            ),
        ],
      ),
    );
    if (picked == null) return;
    await ref
        .read(sharingControllerProvider.notifier)
        .moveAccount(account.id, picked.id);
  }
}
