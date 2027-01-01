import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_page.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/presentation/budget_tile.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home/presentation/home_providers.dart';
import 'package:zeni/features/home/presentation/month_section.dart';
import 'package:zeni/features/home/presentation/space_chips.dart';
import 'package:zeni/features/home/presentation/todo_section.dart';
import 'package:zeni/features/home/presentation/upcoming.dart';
import 'package:zeni/features/late_changes/presentation/figures_without.dart';
import 'package:zeni/features/notifications/presentation/activity_button.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Where the month stands, what waits for the user, and what comes next.
class HomePage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(currentProfileProvider).value;
    final space = ref.watch(currentSpaceProvider).value;
    final accounts = ref.watch(accountsProvider).value;
    final hidden = ref.watch(amountsHiddenProvider);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 4,
        leading: IconButton(
          tooltip: l10n.homeProfile,
          icon: CircleAvatar(
            radius: 16,
            foregroundImage: profile?.avatarUrl == null
                ? null
                : NetworkImage(profile!.avatarUrl!),
            child: const Icon(Icons.person_outline, size: 20),
          ),
          onPressed: () => unawaited(const SettingsRoute().push<void>(context)),
        ),
        title: Text(
          profile == null
              ? l10n.appTitle
              : l10n.homeGreeting(profile.firstName),
        ),
        actions: [
          IconButton(
            tooltip: hidden ? l10n.homeShowAmounts : l10n.homeHideAmounts,
            icon: Icon(
              hidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: ref.read(amountsHiddenProvider.notifier).toggle,
          ),
          const ActivityButton(),
        ],
      ),
      body: RefreshPlaceholders(
        onRefresh: ref.read(appSyncProvider.notifier).refresh,
        child: ListView(
          key: const PageStorageKey('home'),
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            const SpaceChips(),
            if (space != null && !space.isPersonal) _Members(space: space),
            const SizedBox(height: 12),
            if (space == null || accounts == null)
              const WaitingForSync()
            else if (accounts.isEmpty) ...[
              _NoAccount(space: space),
              if (!space.isPersonal) TodoSection(space: space),
            ] else ...[
              const _Month(),
              TodoSection(space: space),
              _Accounts(accounts: accounts),
              const _Upcoming(),
              const _BudgetsToWatch(),
            ],
          ],
        ),
      ),
    );
  }
}

/// The people of a group and the way to its settings.
class _Members extends ConsumerWidget {
  const new({required this.space});

  final Space space;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final members = ref.watch(spaceMembersProvider(space.id)).value ?? const [];
    if (members.isEmpty) return const SizedBox.shrink();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      leading: MemberAvatars(members: members),
      title: Text(
        members.map((member) => member.displayName).join(', '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(l10n.spaceSettings),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(const SpaceRoute().push<void>(context)),
    );
  }
}

/// The current month, or why it cannot be shown. Without a current account,
/// there is nothing to tell, now or later.
class _Month extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(countedAccountsProvider).isEmpty) {
      return const SizedBox.shrink();
    }
    final timeline = ref.watch(monthTimelineProvider);
    if (timeline == null) return const WaitingForSync();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MonthSection(timeline: timeline),
        FiguresWithout(
          spaceId: ref.watch(currentSpaceProvider).value?.id,
          alignment: AlignmentDirectional.center,
        ),
      ],
    );
  }
}

/// The first steps: a bank to link, or accounts to bring to a group.
class _NoAccount extends ConsumerWidget {
  const new({required this.space});

  final Space space;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (!(ref.watch(accountsKnownProvider).value ?? false)) {
      return const WaitingForSync();
    }
    return space.isPersonal
        ? EmptyState(
            icon: Icons.spa_outlined,
            title: l10n.firstUseTitle,
            text: l10n.firstUseBody,
            action: l10n.accountsLinkBank,
            onAction: () =>
                unawaited(openForm(context, const InstitutionsRoute())),
          )
        : EmptyState(
            icon: Icons.group_outlined,
            title: l10n.spaceAccounts,
            text: l10n.spaceAccountsHelp,
            action: l10n.spaceSettings,
            onAction: () => unawaited(const SpaceRoute().push<void>(context)),
          );
  }
}

/// The accounts side by side, after the way to all their operations mixed.
class _Accounts extends ConsumerWidget {
  const new({required this.accounts});

  final List<Account> accounts;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final count = ref.watch(accountsWithOperationsProvider).length;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(
            title: l10n.accountsTitle,
            action: l10n.seeAll,
            onAction: () => const AccountsRoute().go(context),
          ),
        ),
        SingleChildScrollView(
          key: const PageStorageKey('home-accounts'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (count > 0)
                  _AccountCard(
                    icon: Icons.receipt_long_outlined,
                    name: l10n.allTransactions,
                    details: l10n.allTransactionsHint(count),
                    color: scheme.primaryContainer,
                    onColor: scheme.onPrimaryContainer,
                    onTap: () => showAllTransactions(context, ref),
                  ),
                for (final account in accounts)
                  _AccountCard(
                    icon: account.kind.icon,
                    name: account.name,
                    amount: account.expectedBalance ?? account.balance,
                    onTap: () => unawaited(openAccount(context, account.id)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const new({
    required this.icon,
    required this.name,
    required this.onTap,
    this.amount,
    this.details,
    this.color,
    this.onColor,
  });

  final IconData icon;
  final String name;
  final Money? amount;
  final String? details;
  final Color? color;
  final Color? onColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.textScalerOf(context).scale(148).clamp(148, 240);
    return SizedBox(
      width: width.toDouble(),
      child: Card(
        color: color,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 20, color: onColor),
                const SizedBox(height: 10),
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(color: onColor),
                ),
                const Spacer(),
                const SizedBox(height: 4),
                if (amount case final amount?)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      context.money(amount),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: amount.isNegative
                            ? theme.colorScheme.error
                            : null,
                      ),
                    ),
                  ),
                if (details case final details?)
                  Text(
                    details,
                    style: theme.textTheme.bodySmall?.copyWith(color: onColor),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The next operations expected.
class _Upcoming extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final items = ref.watch(upcomingItemsProvider);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: l10n.upcomingTitle,
            action: l10n.seeAll,
            onAction: () =>
                unawaited(const ProvisionsRoute().push<void>(context)),
          ),
          Card(
            child: Column(
              children: [
                if (items.isEmpty)
                  ListTile(
                    leading: const Icon(Icons.event_available_outlined),
                    title: Text(l10n.upcomingEmpty),
                  ),
                for (final item in items.take(3)) UpcomingTile(item: item),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The budgets that go faster than the month, or are over.
class _BudgetsToWatch extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final overview = ref.watch(currentBudgetOverviewProvider).value;
    if (overview == null) return const SizedBox.shrink();
    final today = ref.watch(clockProvider);
    final watched = overview.toWatch(today);
    if (watched.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: l10n.budgetsWatch,
            action: l10n.seeAll,
            onAction: () => const BudgetsRoute().go(context),
          ),
          Card(
            child: Column(
              children: [
                for (final budget in watched.take(3))
                  BudgetTile(
                    progress: budget,
                    overview: overview,
                    onTap: () {
                      // The page follows the month of the budget tab.
                      ref.read(budgetMonthOffsetProvider.notifier).reset();
                      unawaited(
                        openInTab(
                          context,
                          BudgetDetailRoute(budgetId: budget.budgetId),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
