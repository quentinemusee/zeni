import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/choose_one.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/presentation/month_start.dart';
import 'package:zeni/features/shared_expenses/domain/usecases/expense_shares.dart';
import 'package:zeni/features/shared_expenses/presentation/settle_debt.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expenses_providers.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/sharing/domain/usecases/sharing_changes.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/sharing/presentation/request_text.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/sharing/presentation/space_accounts_section.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Tells that a change of the current space waits for the other members,
/// when it does.
void notifyAgreement(BuildContext context, WidgetRef ref) {
  final space = ref.read(currentSpaceProvider).value;
  final me = ref.read(authUserIdProvider);
  if (space == null || space.isPersonal || me == null) return;
  final members = ref.read(spaceMembersProvider(space.id)).value ?? const [];
  if (changeNeedsAgreement(members, me)) {
    showMessage(context, context.l10n.agreementSent);
  }
}

/// The page of a group while the personal space shows, when the user has just
/// left the group or opened an old link: the way back home.
class NoGroupPage extends StatelessWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.spaceSettings)),
      body: Center(
        child: SingleChildScrollView(
          child: EmptyState(
            icon: Icons.group_off_outlined,
            title: l10n.spaceNone,
            action: l10n.spaceBackHome,
            onAction: () => const HomeRoute().go(context),
          ),
        ),
      ),
    );
  }
}

/// The current shared space: members, invitations, shared settings,
/// requests and history.
class SpacePage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final space = ref.watch(currentSpaceProvider).value;
    final me = ref.watch(authUserIdProvider);
    if (space != null && space.isPersonal) return const NoGroupPage();
    if (space == null || me == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: WaitingForSync()),
      );
    }
    final members = ref.watch(spaceMembersProvider(space.id)).value ?? const [];
    final requests =
        ref.watch(spaceRequestsProvider(space.id)).value ?? const [];
    final busy = ref.watch(sharingControllerProvider).isLoading;
    final controller = ref.read(sharingControllerProvider.notifier);
    final mine = members.where((m) => m.userId == me).firstOrNull;
    final names = {for (final m in members) m.userId: m.displayName};
    final pending = [
      for (final r in requests)
        if (r.status == SpaceRequestStatus.pending) r,
    ];
    final history = [
      for (final r in requests)
        if (r.status != SpaceRequestStatus.pending) r,
    ];
    final combinedAsked = pending.any(
      (r) => r.kind == SpaceRequestKind.combinedView,
    );

    Future<bool> change(
      Future<Result<void, Failure>> Function(SharingRepository sharing) action,
    ) async => !ReadOnly.refuses(context) && await controller.change(action);

    Widget requestTile(SpaceRequest request) {
      final author = names[request.createdBy] ?? l10n.requestFormerMember;
      final actions = [
        if (request.awaits(me)) ...[
          IconButton(
            tooltip: l10n.requestRefuse,
            icon: const Icon(Icons.close),
            onPressed: busy
                ? null
                : () => change((s) => s.respond(request.id, accept: false)),
          ),
          IconButton(
            tooltip: l10n.requestAccept,
            icon: const Icon(Icons.check),
            onPressed: busy
                ? null
                : () => change((s) => s.respond(request.id, accept: true)),
          ),
        ],
        if (request.status == SpaceRequestStatus.pending &&
            request.createdBy == me)
          TextButton(
            onPressed: busy ? null : () => change((s) => s.cancel(request.id)),
            child: Text(l10n.requestCancel),
          ),
        if (request.canRevert)
          TextButton(
            onPressed: busy ? null : () => change((s) => s.revert(request.id)),
            child: Text(l10n.requestUndo),
          ),
      ];
      return ActionTile(
        title: RequestText(request: request),
        subtitle: Text(
          l10n.requestBy(
            author,
            requestStatusLabel(l10n, request.status),
            l10n.formatShortDate(request.createdAt),
          ),
        ),
        trailing: actions.isEmpty ? null : Wrap(spacing: 4, children: actions),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(spaceLabel(l10n, space)),
        actions: [
          IconButton(
            tooltip: l10n.spaceRename,
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final name = await askText(
                context,
                title: l10n.spaceRename,
                label: l10n.spaceName,
                initial: space.name,
                maxLength: spaceNameMaxLength,
              );
              if (name != null) await controller.rename(space.id, name);
            },
          ),
        ],
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: RefreshIndicator(
        onRefresh: controller.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            16,
            0,
            16,
            32,
          ).aboveNavigationBar(context),
          children: [
            // What waits for an answer comes first.
            if (pending.isNotEmpty) ...[
              SectionHeader(title: l10n.spacePending, padding: _first),
              Card(
                child: Column(
                  children: [
                    for (final request in pending) requestTile(request),
                  ],
                ),
              ),
            ],
            SectionHeader(
              title: l10n.spaceMembers,
              padding: pending.isEmpty ? _first : _next,
            ),
            Card(
              child: Column(
                children: [
                  for (final member in members)
                    ListTile(
                      leading: MemberAvatar.of(member),
                      title: Text(
                        member.userId == me
                            ? l10n.spaceYou(member.displayName)
                            : member.displayName,
                      ),
                      subtitle: member.isOwner ? Text(l10n.spaceOwner) : null,
                      trailing: member.trustAll
                          ? Tooltip(
                              message: l10n.spaceTrustAll,
                              child: const Icon(Icons.verified_user_outlined),
                            )
                          : null,
                    ),
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      child: const Icon(Icons.person_add_alt),
                    ),
                    title: Text(l10n.spaceInvite),
                    onTap: busy ? null : () => _invite(context, ref, space),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _BalanceCard(spaceId: space.id),
            SpaceAccountsSection(space: space, me: me),
            SectionHeader(title: l10n.spaceRules),
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: Text(l10n.spaceTrustAll),
                    subtitle: Text(l10n.spaceTrustAllHelp),
                    value: mine?.trustAll ?? false,
                    onChanged: busy || mine == null
                        ? null
                        : (trust) => change(
                            (s) => s.setTrustAll(space.id, trust: trust),
                          ),
                  ),
                  SwitchListTile(
                    title: Text(l10n.spaceCombinedView),
                    subtitle: Text(
                      combinedAsked && !space.combinedView
                          ? l10n.spaceCombinedViewWaiting
                          : l10n.spaceCombinedViewHelp,
                    ),
                    value: space.combinedView || combinedAsked,
                    onChanged: busy
                        ? null
                        : (enabled) async {
                            final done = await change(
                              (s) =>
                                  s.setCombinedView(space.id, enabled: enabled),
                            );
                            if (done && enabled && context.mounted) {
                              notifyAgreement(context, ref);
                            }
                          },
                  ),
                  ListTile(
                    title: Text(l10n.spaceExpenseMode),
                    subtitle: Text(
                      expenseModeLabel(l10n, space.sharedExpenseMode),
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: busy ? null : () => _pickMode(context, ref, space),
                  ),
                  ListTile(
                    title: Text(l10n.settingsMonthStart),
                    subtitle: Text(
                      l10n.settingsMonthStartDay(space.budgetMonthStartDay),
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => chooseMonthStart(context, ref, space),
                  ),
                  ListTile(
                    title: Text(l10n.spaceExpenseSplit),
                    subtitle: Text(splitText(l10n, space.expenseSplit, names)),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: busy || members.isEmpty
                        ? null
                        : () => _pickSplit(context, ref, space, members, me),
                  ),
                ],
              ),
            ),
            SectionHeader(title: l10n.spaceHistory),
            Card(
              child: Column(
                children: [
                  if (history.isEmpty)
                    ListTile(title: Text(l10n.spaceHistoryEmpty)),
                  for (final request in history) requestTile(request),
                ],
              ),
            ),
            const SizedBox(height: 28),
            OutlinedButton.icon(
              icon: const Icon(Icons.logout),
              label: Text(l10n.spaceLeave),
              onPressed: busy
                  ? null
                  : () async {
                      if (!await confirmAction(
                        context,
                        l10n.spaceLeaveConfirm(spaceLabel(l10n, space)),
                        l10n.spaceLeave,
                      )) {
                        return;
                      }
                      final left = await controller.leave(space.id);
                      if (left && context.mounted) {
                        Navigator.of(context).maybePop();
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  static const _first = EdgeInsets.fromLTRB(4, 8, 4, 8);
  static const _next = EdgeInsets.fromLTRB(4, 28, 4, 8);

  Future<void> _pickMode(
    BuildContext context,
    WidgetRef ref,
    Space space,
  ) async {
    final l10n = context.l10n;
    final mode = await chooseOne(
      context,
      title: l10n.spaceExpenseMode,
      options: SharedExpenseMode.values,
      current: space.sharedExpenseMode,
      label: (mode) => expenseModeLabel(l10n, mode),
    );
    if (mode == null) return;
    final done = await ref
        .read(sharingControllerProvider.notifier)
        .change((s) => s.setExpenseMode(space.id, mode));
    if (done && context.mounted) notifyAgreement(context, ref);
  }

  Future<void> _pickSplit(
    BuildContext context,
    WidgetRef ref,
    Space space,
    List<SpaceMember> members,
    String me,
  ) async {
    if (ReadOnly.refuses(context)) return;
    final picked = await showDialog<({Map<String, int>? split})>(
      context: context,
      builder: (_) =>
          _SplitDialog(split: space.expenseSplit, members: members, me: me),
    );
    if (picked == null || sameSplit(picked.split, space.expenseSplit)) return;
    if (!context.mounted) return;
    final done = await ref
        .read(sharingControllerProvider.notifier)
        .change((s) => s.setExpenseSplit(space.id, picked.split));
    if (done && context.mounted) notifyAgreement(context, ref);
  }

  Future<void> _invite(BuildContext context, WidgetRef ref, Space space) async {
    if (ReadOnly.refuses(context)) return;
    final result = await ref
        .read(sharingRepositoryProvider)
        .createInvitation(space.id);
    if (!context.mounted) return;
    switch (result) {
      case Err(:final failure):
        showFailure(context, failure);
      case Ok(:final value):
        final link = invitationLink(value, dev: AppConfig.isDev).toString();
        await showSheet<void>(
          context,
          builder: (_) => _InviteSheet(link: link),
        );
    }
  }
}

/// What the user owes or is owed in the group: the way to the details.
class _BalanceCard extends ConsumerWidget {
  const new({required this.spaceId});

  final String spaceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final me = ref.watch(authUserIdProvider);
    final debts = ref.watch(settlePlanProvider(spaceId)).value ?? const [];
    final mine = debts.where((d) => d.fromUser == me || d.toUser == me);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.balance_outlined),
        title: Text(l10n.balanceTitle),
        subtitle: Text(
          mine.isEmpty
              ? l10n.balanceSettled
              : [for (final debt in mine) debtText(context, ref, debt)]
                    .join('\n'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(const BalanceRoute().push<void>(context)),
      ),
    );
  }
}

/// Asks for the default split: equal parts or a percentage per member.
class _SplitDialog extends StatefulWidget {
  const new({required this.split, required this.members, required this.me});

  final Map<String, int>? split;
  final List<SpaceMember> members;
  final String me;

  @override
  State<_SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<_SplitDialog> {
  late bool _percent = widget.split != null;
  late final Map<String, TextEditingController> _fields = {
    for (final member in widget.members)
      member.userId: TextEditingController(
        text: '${widget.split?[member.userId] ?? 0}',
      ),
  };
  bool _invalid = false;

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_percent) {
      Navigator.of(context).pop((split: null));
      return;
    }
    final split = {
      for (final MapEntry(:key, :value) in _fields.entries)
        key: int.tryParse(value.text.trim()) ?? -1,
    };
    if (!validSplit(split, _fields.keys)) {
      setState(() => _invalid = true);
      return;
    }
    Navigator.of(context).pop((split: split));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.spaceExpenseSplit),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(l10n.spaceExpenseSplitEqual),
                ),
                ButtonSegment(
                  value: true,
                  label: Text(l10n.spaceExpenseSplitPercent),
                ),
              ],
              selected: {_percent},
              onSelectionChanged: (selected) =>
                  setState(() => _percent = selected.single),
            ),
            if (_percent)
              for (final member in widget.members)
                TextField(
                  controller: _fields[member.userId],
                  decoration: InputDecoration(
                    labelText: member.userId == widget.me
                        ? l10n.spaceYou(member.displayName)
                        : member.displayName,
                    suffixText: '%',
                  ),
                  keyboardType: TextInputType.number,
                ),
            if (_percent && _invalid)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  l10n.spaceExpenseSplitInvalid,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(onPressed: _save, child: Text(l10n.save)),
      ],
    );
  }
}

class _InviteSheet extends ConsumerStatefulWidget {
  const new({required this.link});

  final String link;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final link = widget.link;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          children: [
            Text(l10n.spaceInviteHelp, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ColoredBox(
              color: Colors.white,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: QrImageView(data: link, size: 220),
              ),
            ),
            const SizedBox(height: 16),
            SelectableText(link, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  icon: Icon(_copied ? Icons.check : Icons.copy),
                  label: Text(
                    _copied ? l10n.spaceInviteCopied : l10n.spaceInviteCopy,
                  ),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: link));
                    if (mounted) setState(() => _copied = true);
                  },
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.share),
                  label: Text(l10n.spaceInviteShare),
                  onPressed: () =>
                      unawaited(ref.read(externalLinksProvider).share(link)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
