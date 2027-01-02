import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/refresh_placeholders.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/pace_bar.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/domain/usecases/contribution_advice.dart';
import 'package:zeni/features/contributions/presentation/contribution_part_tile.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/contributions/presentation/need_tile.dart';
import 'package:zeni/features/contributions/presentation/sender_question.dart';
import 'package:zeni/features/sharing/presentation/request_tile.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Who pays what each month into the joint account of the group shown: what
/// waits for the user first, then this month, what it pays for, and the other
/// months.
class ContributionsPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final space = ref.watch(currentSpaceProvider).value;
    if (space != null && space.isPersonal) return const NoGroupPage();
    final contributions = space == null
        ? null
        : ref.watch(contributionsProvider(space.id)).value;
    final current = ref.watch(currentBudgetMonthProvider);
    final month = ref.watch(contributionMonthProvider);
    if (space == null ||
        contributions == null ||
        current == null ||
        month == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: WaitingForSync()),
      );
    }
    final members = ref.watch(contributingMembersProvider(space.id));
    final asked = ref.watch(askedContributionsProvider(space.id));
    final unknown = ref.watch(unknownTransfersProvider);
    final plan = contributions.latestPlan;
    final advice = plan == null || asked != null || members.isEmpty
        ? null
        : adviceOn(plan, computed: contributions.computed, members: members);
    // The latest first; what is on top is not said twice.
    final others = {
      for (final part in contributions.members)
        if (plan == null || part.month != month) part.month,
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.contributionsTitle),
        actions: [
          if (plan != null)
            IconButton(
              tooltip: l10n.contributionsEdit,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => openForm(context, const ContributionPlanRoute()),
            ),
        ],
      ),
      body: RefreshPlaceholders(
        onRefresh: ref.read(sharingControllerProvider.notifier).refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(
            16,
            8,
            16,
            32,
          ).aboveNavigationBar(context),
          children: [
            if (asked != null) ...[
              SectionHeader(title: l10n.spacePending, padding: _first),
              Card(child: RequestTile(request: asked)),
              const SizedBox(height: 12),
            ],
            if (unknown.firstOrNull case final transfer?) ...[
              SenderQuestion(
                // The next question is another card.
                key: ValueKey(transfer.id),
                spaceId: space.id,
                transfer: transfer,
                others: unknown.length - 1,
              ),
              const SizedBox(height: 12),
            ],
            if (plan != null)
              _MonthCard(
                spaceId: space.id,
                contributions: contributions,
                month: month,
              )
            else if (asked == null)
              _FirstStep(contributions: contributions, current: current),
            if (plan != null && advice != null) ...[
              const SizedBox(height: 12),
              _AdviceCard(
                advice: advice,
                plan: plan,
                contributions: contributions,
              ),
            ],
            if (contributions.computed case final computed?) ...[
              SectionHeader(title: l10n.contributionsPays),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      title: Text(l10n.contributionsPlanned),
                      trailing: Text(
                        context.money(computed),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    for (final item in contributions.need) NeedTile(item: item),
                  ],
                ),
              ),
            ],
            if (others.isNotEmpty) ...[
              SectionHeader(title: l10n.contributionsOtherMonths),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final other in others)
                      _OtherMonth(
                        key: PageStorageKey(other.key),
                        spaceId: space.id,
                        contributions: contributions,
                        month: other,
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static const _first = EdgeInsets.fromLTRB(4, 0, 4, 8);
}

/// What was asked of the members in a month and what they paid of it, summed.
({Money? expected, Money received}) _sum(List<MemberContribution> parts) {
  final zero = Money.zero(parts.first.received.currency);
  final expected = [for (final part in parts) ?part.expected];
  return (
    expected: expected.isEmpty
        ? null
        : expected.reduce((sum, amount) => sum + amount),
    received: parts.fold(zero, (sum, part) => sum + part.received),
  );
}

/// The month that matters now: how much arrived, and the part of each.
class _MonthCard extends ConsumerWidget {
  const new({
    required this.spaceId,
    required this.contributions,
    required this.month,
  });

  final String spaceId;
  final Contributions contributions;
  final BudgetMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final plan = contributions.planOf(month)!;
    final parts = contributions.of(month);
    final isSeen = ref.watch(contributionsAreSeenProvider(month));
    final received = parts.isEmpty
        ? Money.zero(plan.need.currency)
        : _sum(parts).received;
    final name = contributionMonthName(context, ref, month);
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(name.capitalized, style: muted),
                const SizedBox(height: 4),
                Text(
                  isSeen
                      ? l10n.contributionsOf(
                          context.money(received),
                          context.money(plan.need),
                        )
                      : l10n.contributionsMonthly(
                          context.money(plan.need),
                          plan.dueDay,
                        ),
                  style: theme.textTheme.titleLarge,
                ),
                if (isSeen) ...[
                  const SizedBox(height: 12),
                  PaceBar(
                    share: received.cents / plan.need.cents,
                    color: context.zeniColors.jade,
                  ),
                ],
              ],
            ),
          ),
          for (final part in parts)
            ContributionPartTile(
              spaceId: spaceId,
              contributions: contributions,
              part: part,
            ),
          if (isSeen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text(l10n.contributionMissingTransfer, style: muted),
            ),
          if (!isSeen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Text(
                ref.watch(jointAccountsProvider).isEmpty
                    ? l10n.contributionsNoAccount
                    : l10n.contributionsNotRead,
                style: muted,
              ),
            ),
        ],
      ),
    );
  }
}

/// The question nobody has answered yet, and the button that does.
class _FirstStep extends ConsumerWidget {
  const new({required this.contributions, required this.current});

  final Contributions contributions;
  final BudgetMonth current;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final paid = paidBefore(current, contributions.members);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.contributionsQuestion, style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              [
                if (contributions.computed case final computed?)
                  l10n.contributionsNeeds(context.money(computed)),
                if (paid != null)
                  l10n.contributionsPaid(
                    contributionMonthName(context, ref, paid.month),
                    context.money(paid.amount),
                  ),
                if (contributions.computed == null && paid == null)
                  l10n.contributionsNeedUnknown,
              ].join(' '),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => openForm(context, const ContributionPlanRoute()),
              child: Text(l10n.contributionsPropose),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why the parts should change, and the form that changes them.
class _AdviceCard extends StatelessWidget {
  const new({
    required this.advice,
    required this.plan,
    required this.contributions,
  });

  final ContributionAdvice advice;
  final ContributionPlan plan;
  final Contributions contributions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Icon(
                  Icons.lightbulb_outline,
                  color: Theme.of(context).colorScheme.primary,
                ),
                Expanded(
                  child: Text(switch (advice) {
                    ContributionAdvice.members =>
                      l10n.contributionsAdviceMembers,
                    ContributionAdvice.need => l10n.contributionsAdviceNeed(
                      context.money(contributions.computed!),
                      context.money(plan.need),
                    ),
                    ContributionAdvice.incomes =>
                      l10n.contributionsAdviceIncomes,
                  }),
                ),
              ],
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () =>
                    openForm(context, const ContributionPlanRoute()),
                child: Text(l10n.contributionsAgain),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Another month, that opens in place.
class _OtherMonth extends ConsumerWidget {
  const new({
    required this.spaceId,
    required this.contributions,
    required this.month,
    super.key,
  });

  final String spaceId;
  final Contributions contributions;
  final BudgetMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final parts = contributions.of(month);
    final (:expected, :received) = _sum(parts);
    final isLate = parts.any((part) => part.isLate);
    return ExpansionTile(
      shape: const Border(),
      leading: isLate
          ? Icon(Icons.schedule, color: context.zeniColors.amber)
          : const Icon(Icons.calendar_month_outlined),
      title: Text(contributionMonthName(context, ref, month).capitalized),
      subtitle: Text(
        expected == null
            ? context.money(received)
            : received.isZero
            ? context.money(expected)
            : l10n.contributionsOf(
                context.money(received),
                context.money(expected),
              ),
      ),
      children: [
        for (final part in parts)
          ContributionPartTile(
            spaceId: spaceId,
            contributions: contributions,
            part: part,
          ),
      ],
    );
  }
}
