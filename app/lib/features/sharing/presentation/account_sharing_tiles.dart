import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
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

/// Asks what the members of [space] see of the personal account
/// [accountId], [current] being the present level.
Future<void> pickAccountVisibility(
  BuildContext context,
  WidgetRef ref,
  String accountId,
  Space space,
  AccountVisibility? current,
) async {
  if (ReadOnly.refuses(context)) return;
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
  if (picked == null || picked.level == current || !context.mounted) return;
  await ref
      .read(sharingControllerProvider.notifier)
      .setVisibility(accountId, space, picked.level);
}

/// The sharing actions on [account], for the sheet of its options: what
/// each shared space sees of a personal account, and moving it to a space.
class AccountSharingTiles extends ConsumerWidget {
  /// Creates the tiles.
  const new({required this.account, required this.run, super.key});

  /// The account.
  final Account account;

  /// Closes the sheet, then runs an action from the page below.
  final ValueChanged<PageAction> run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    final personal = ref.watch(personalSpaceProvider).value;
    final visibilities =
        ref.watch(accountVisibilitiesProvider).value ??
        const <AccountVisibilityKey, AccountVisibility>{};
    final shared = [
      for (final s in spaces)
        if (!s.isPersonal) s,
    ];
    final isMine = personal != null && account.spaceId == personal.id;
    final mySpaces = {for (final s in spaces) s.id};
    // A bank account becomes common from the screen of the group.
    final movable =
        account.connectionId == null && mySpaces.contains(account.spaceId);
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
              onTap: () => run(
                (context, ref) => pickAccountVisibility(
                  context,
                  ref,
                  account.id,
                  space,
                  visibilities[(accountId: account.id, spaceId: space.id)],
                ),
              ),
            ),
        if (movable && targets.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.drive_file_move_outline),
            title: Text(l10n.accountMove),
            subtitle: Text(l10n.accountMoveHelp),
            onTap: () =>
                run((context, ref) => _pickSpace(context, ref, targets)),
          ),
      ],
    );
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
    if (picked == null || !context.mounted) return;
    await ref
        .read(sharingControllerProvider.notifier)
        .moveAccount(account.id, picked.id);
  }
}
