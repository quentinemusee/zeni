import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/consent_banner.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/month_recap.dart';
import 'package:zeni/features/budgets/presentation/month_recap_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/home/presentation/home_providers.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_tiles.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_updates.dart';
import 'package:zeni/features/late_changes/presentation/returned_cards.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/notifications/presentation/alerts_offer.dart';
import 'package:zeni/features/notifications/presentation/phone_alerts.dart';
import 'package:zeni/features/settings/presentation/crash_report_tiles.dart';
import 'package:zeni/features/settings/presentation/crash_reporting.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/presentation/settle_debt.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/request_text.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/sharing/presentation/waiting_requests.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// What waits for the user, the most urgent first, each with its action.
class TodoSection extends ConsumerStatefulWidget {
  /// Creates the section of [space].
  const new({required this.space, super.key});

  /// The space shown.
  final Space space;

  @override
  ConsumerState<TodoSection> createState() => _TodoSectionState();
}

class _TodoSectionState extends ConsumerState<TodoSection> {
  static const _shown = 3;

  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final space = widget.space;
    final now = ref.watch(clockProvider);
    final me = ref.watch(authUserIdProvider);
    final sort = ref.watch(sortCountsProvider);
    final banks = [
      for (final connection
          in ref.watch(bankConnectionsProvider).value ??
              const <BankConnection>[])
        if (connection.consentState(now) != ConsentState.valid) connection,
    ];
    final (expired, expiring) = (
      banks.where((b) => b.consentState(now) == ConsentState.expired),
      banks.where((b) => b.consentState(now) != ConsentState.expired),
    );
    final transfers = space.isPersonal
        ? const <SettleTransfer>[]
        : ref.watch(myTransfersProvider(space.id));
    final requests = space.isPersonal
        ? const <SpaceRequest>[]
        : ref.watch(requestsForMeProvider(space.id));

    final items = [
      // What the user thinks is done, and is not: before anything else.
      for (final card in ref.watch(returnedCardsProvider))
        ReturnedTile(card, key: ValueKey(card.first.id)),
      // Then, while the user still knows what they were doing.
      if (ref.watch(crashReportingProvider).value == CrashReportStatus.waiting)
        const CrashOfferTile(),
      // It has just been put on the home screen, where it shows nothing.
      if (ref.watch(offersWidgetAmountsProvider))
        const WidgetAmountsOfferTile(),
      for (final request in requests) _RequestTile(request: request),
      for (final connection in expired) _ConsentTile(connection: connection),
      if (ref.watch(lateContributionProvider) case final part?)
        _LateContributionTile(part: part),
      for (final transfer in transfers)
        if (transfer.fromUser == me) _DebtTile(debt: transfer),
      if (ref.watch(unknownTransfersProvider).firstOrNull case final transfer?)
        _SenderTile(transfer: transfer),
      if (ref.watch(endedMonthProvider) case final month?)
        _EndedMonthTile(month: month),
      if (sort.thisMonth > 0) _SortTile(count: sort.thisMonth),
      for (final connection in expiring) _ConsentTile(connection: connection),
      for (final transfer in transfers)
        if (transfer.fromUser != me) _DebtTile(debt: transfer),
      if (!space.isPersonal)
        for (final request in ref.watch(requestsForOthersProvider(space.id)))
          _WaitingTile(request: request),
      if (ref.watch(offersAlertsProvider)) const AlertsOfferTile(),
    ];
    final hidden = _all ? 0 : items.length - _shown;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: l10n.todoTitle),
          Card(
            child: Column(
              children: [
                if (items.isEmpty)
                  ListTile(
                    leading: Icon(
                      Icons.check_circle_outline,
                      color: context.zeniColors.jade,
                    ),
                    title: Text(l10n.todoNothing),
                  ),
                ...items.take(hidden > 0 ? _shown : items.length),
                if (hidden > 0)
                  ListTile(
                    title: Text(
                      l10n.todoMore(hidden),
                      style: TextStyle(color: theme.colorScheme.primary),
                    ),
                    trailing: const Icon(Icons.expand_more),
                    onTap: () => setState(() => _all = true),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The month that ended: how it went waits among the budgets.
class _EndedMonthTile extends ConsumerWidget {
  const new({required this.month});

  final BudgetMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return ListTile(
      leading: Icon(recapIcon, color: context.zeniColors.indigo),
      title: Text(monthOverText(l10n, month)),
      subtitle: Text(l10n.monthOverHint),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showBudgetMonth(context, ref, month),
    );
  }
}

/// The transactions to sort, a card at a time.
///
/// Only those of the current month: the older ones are a click away in the
/// list of the transactions, and no reason to worry every day.
class _SortTile extends ConsumerWidget {
  const new({required this.count});

  final int count;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final month = ref.watch(currentBudgetMonthProvider);
    return ListTile(
      leading: Icon(Icons.style_outlined, color: context.zeniColors.jade),
      title: Text(l10n.transactionsToSort(count)),
      subtitle: Text(l10n.todoSortHint),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(
        openForm(
          context,
          QuickSortRoute(
            month: month == null ? null : DateTime(month.year, month.month),
          ),
          keeps: 'sort',
        ),
      ),
    );
  }
}

/// A link with a bank to renew.
class _ConsentTile extends ConsumerWidget {
  const new({required this.connection});

  final BankConnection connection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.zeniColors;
    final now = ref.watch(clockProvider);
    final expired = connection.consentState(now) == ConsentState.expired;
    void renew() => unawaited(renewConsent(context, ref, connection));
    return ActionTile(
      leading: Icon(
        Icons.link_off,
        color: expired ? colors.vermilion : colors.amber,
      ),
      title: Text(consentText(context, connection, now)),
      trailing: TextButton(
        onPressed: renew,
        child: Text(context.l10n.reconnect),
      ),
      onTap: renew,
    );
  }
}

/// A change another member proposes.
class _RequestTile extends ConsumerWidget {
  const new({required this.request});

  final SpaceRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final members =
        ref.watch(spaceMembersProvider(request.spaceId)).value ?? const [];
    final names = {for (final m in members) m.userId: m.displayName};
    final busy = ref.watch(sharingControllerProvider).isLoading;
    void respond({required bool accept}) {
      if (ReadOnly.refuses(context)) return;
      unawaited(
        ref
            .read(sharingControllerProvider.notifier)
            .change((sharing) => sharing.respond(request.id, accept: accept)),
      );
    }

    return ActionTile(
      leading: Icon(
        Icons.how_to_vote_outlined,
        color: context.zeniColors.indigo,
      ),
      title: Text(
        l10n.todoRequest(names[request.createdBy] ?? l10n.requestFormerMember),
      ),
      subtitle: RequestText(request: request),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.requestRefuse,
            icon: const Icon(Icons.close),
            onPressed: busy ? null : () => respond(accept: false),
          ),
          IconButton.filledTonal(
            tooltip: l10n.requestAccept,
            icon: const Icon(Icons.check),
            onPressed: busy ? null : () => respond(accept: true),
          ),
        ],
      ),
      onTap: () => unawaited(const SpaceRoute().push<void>(context)),
    );
  }
}

/// A change the user agreed to, that the other members have not answered.
class _WaitingTile extends StatelessWidget {
  const new({required this.request});

  final SpaceRequest request;

  @override
  Widget build(BuildContext context) => ActionTile(
    leading: Icon(
      Icons.hourglass_top_outlined,
      color: context.zeniColors.indigo,
    ),
    title: Text(context.l10n.todoWaiting),
    subtitle: RequestText(request: request),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => unawaited(const SpaceRoute().push<void>(context)),
  );
}

/// What the user pays each month to the joint account, when it did not
/// arrive.
class _LateContributionTile extends StatelessWidget {
  const new({required this.part});

  final MemberContribution part;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(contributionIcon, color: context.zeniColors.amber),
    title: Text(context.l10n.contributionNotArrived),
    subtitle: Text(
      contributionDueText(
        context,
        expected: part.expected!,
        received: part.received,
        dueOn: part.dueOn!,
      ),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => unawaited(const ContributionsRoute().push<void>(context)),
  );
}

/// A transfer to the joint account that several members may have sent.
class _SenderTile extends StatelessWidget {
  const new({required this.transfer});

  final AccountTransaction transfer;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListTile(
      leading: Icon(contributionIcon, color: context.zeniColors.indigo),
      title: Text(l10n.contributionWho),
      subtitle: Text(
        l10n.contributionReceived(
          context.money(transfer.amount),
          l10n.formatShortDate(transfer.bookedAt),
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(const ContributionsRoute().push<void>(context)),
    );
  }
}

/// A payment between the user and another member.
class _DebtTile extends ConsumerWidget {
  const new({required this.debt});

  final SettleTransfer debt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.zeniColors;
    final mine = debt.fromUser == ref.watch(authUserIdProvider);
    return ActionTile(
      leading: Icon(
        Icons.balance_outlined,
        color: mine ? colors.amber : colors.jade,
      ),
      title: Text(debtText(context, ref, debt)),
      trailing: SettleButton(debt: debt),
      onTap: () => unawaited(const BalanceRoute().push<void>(context)),
    );
  }
}
