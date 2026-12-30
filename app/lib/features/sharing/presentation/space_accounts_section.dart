import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/common_account.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/presentation/account_sharing_tiles.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// The accounts of a shared space on its screen: the common accounts, and
/// the user's personal accounts, each of which can become common or be
/// shown there.
class SpaceAccountsSection extends ConsumerWidget {
  /// Creates the section.
  const new({required this.space, required this.me, super.key});

  /// The shared space.
  final Space space;

  /// The user's id.
  final String me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final busy = ref.watch(sharingControllerProvider).isLoading;
    final accounts = ref.watch(cachedAccountsProvider).value ?? const [];
    final sources =
        ref.watch(accountSourcesProvider).value ?? const <AccountSource>[];
    final personal = ref.watch(personalSpaceProvider).value;
    final visibilities =
        ref.watch(accountVisibilitiesProvider).value ??
        const <AccountVisibilityKey, AccountVisibility>{};
    final own = {
      ...?ref.watch(bankConnectionsProvider).value?.map((c) => c.id),
    };
    final common = [
      for (final account in accounts)
        if (account.spaceId == space.id && !account.isCard) account,
    ];
    final mine = [
      for (final account in accounts)
        if (personal != null &&
            account.spaceId == personal.id &&
            !account.isCard)
          account,
    ];

    bool feeds(Account account) => feedsAccount(
      accountId: account.id,
      connectionId: account.connectionId,
      ownConnections: own,
      sources: sources,
      userId: me,
    );
    // The common bank accounts [account] may be the same as: those the
    // user's bank does not feed yet.
    List<Account> sameCandidates(Account account) => [
      for (final other in common)
        if (other.id != account.id && !other.isManual && !feeds(other)) other,
    ];

    Widget commonTile(Account account) {
      final canMerge =
          !account.isManual &&
          own.contains(account.connectionId) &&
          hasOneSource(account.id, sources) &&
          sameCandidates(account).isNotEmpty;
      final canStop = account.isManual || feeds(account);
      return ListTile(
        leading: const Icon(Icons.account_balance_outlined),
        title: Text(account.name),
        subtitle: Text(
          account.isManual
              ? l10n.spaceAccountManual
              : l10n.spaceAccountFeeders(feederCount(account.id, sources)),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canMerge)
              IconButton(
                tooltip: l10n.spaceAccountSameAs,
                icon: const Icon(Icons.merge),
                onPressed: busy
                    ? null
                    : () => _askSame(
                        context,
                        ref,
                        account,
                        sameCandidates(account),
                      ),
              ),
            Semantics(
              label: l10n.spaceAccountCommon(account.name),
              child: Switch(
                value: true,
                onChanged: busy || !canStop || personal == null
                    ? null
                    : (_) => _stop(context, ref, account, personal),
              ),
            ),
          ],
        ),
      );
    }

    Widget personalTile(Account account) {
      final level = visibilities[(accountId: account.id, spaceId: space.id)];
      final canShare = account.isManual || own.contains(account.connectionId);
      return ListTile(
        leading: const Icon(Icons.person_outline),
        title: Text(account.name),
        subtitle: Text(l10n.spaceAccountPersonal(visibilityLabel(l10n, level))),
        onTap: busy
            ? null
            : () =>
                  pickAccountVisibility(context, ref, account.id, space, level),
        trailing: Semantics(
          label: l10n.spaceAccountCommon(account.name),
          child: Switch(
            value: false,
            onChanged: busy || !canShare
                ? null
                : (_) => _share(context, ref, account, sameCandidates(account)),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(title: l10n.spaceAccounts),
        Card(
          child: Column(
            children: [
              for (final account in common) commonTile(account),
              for (final account in mine) personalTile(account),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Text(
                  l10n.spaceAccountsHelp,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    Account account,
    List<Account> candidates,
  ) async {
    if (ReadOnly.refuses(context)) return;
    final controller = ref.read(sharingControllerProvider.notifier);
    if (account.isManual) {
      await controller.moveAccount(account.id, space.id);
      return;
    }
    final common = await controller.shareAccount(account.id, space.id);
    if (common == null || !context.mounted) return;
    if (common != account.id) {
      showMessage(context, context.l10n.spaceAccountMerged);
    } else if (candidates.isNotEmpty) {
      await _askSame(context, ref, account, candidates);
    }
  }

  /// Asks whether [account] is one of [candidates]; if so they become one,
  /// once the other members agree.
  Future<void> _askSame(
    BuildContext context,
    WidgetRef ref,
    Account account,
    List<Account> candidates,
  ) async {
    final l10n = context.l10n;
    final same = await showDialog<Account>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(l10n.spaceAccountSameAsQuestion(account.name)),
        children: [
          for (final candidate in candidates)
            ListTile(
              leading: const Icon(Icons.account_balance_outlined),
              title: Text(candidate.name),
              subtitle: candidate.ibanMasked == null
                  ? null
                  : Text(candidate.ibanMasked!),
              onTap: () => Navigator.of(dialogContext).pop(candidate),
            ),
          ListTile(
            leading: const Icon(Icons.close),
            title: Text(l10n.spaceAccountSameAsNo),
            onTap: () => Navigator.of(dialogContext).pop(),
          ),
        ],
      ),
    );
    if (same == null) return;
    final done = await ref
        .read(sharingControllerProvider.notifier)
        .mergeAccount(account.id, same.id);
    if (!done || !context.mounted) return;
    final me = ref.read(authUserIdProvider);
    final members = ref.read(spaceMembersProvider(space.id)).value ?? const [];
    if (me != null && changeNeedsAgreement(members, me)) {
      showMessage(context, l10n.agreementSent);
    } else {
      showMessage(context, l10n.spaceAccountMerged);
    }
  }

  Future<void> _stop(
    BuildContext context,
    WidgetRef ref,
    Account account,
    Space personal,
  ) async {
    if (ReadOnly.refuses(context)) return;
    final controller = ref.read(sharingControllerProvider.notifier);
    if (account.isManual) {
      await controller.moveAccount(account.id, personal.id);
      return;
    }
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(l10n.spaceAccountUnshareConfirm(account.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.spaceAccountUnshare),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await controller.unshareAccount(account.id);
  }
}
