import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/ui/action_tile.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/day_picker.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/domain/usecases/contribution_advice.dart';
import 'package:zeni/features/contributions/domain/usecases/split_need.dart';
import 'package:zeni/features/contributions/presentation/contribution_texts.dart';
import 'package:zeni/features/contributions/presentation/contributions_controller.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/contributions/presentation/income_sheet.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Divides what the joint account of the group shown needs each month between
/// its members.
class ContributionPlanPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final space = ref.watch(currentSpaceProvider).value;
    if (space != null && space.isPersonal) return const NoGroupPage();
    final month = ref.watch(currentBudgetMonthProvider);
    if (space == null || month == null) return const _Waiting();
    final contributions = ref.watch(contributionsProvider(space.id)).value;
    final members = ref.watch(contributingMembersProvider(space.id));
    // What another member proposed is where the form starts from.
    final requests = ref.watch(spaceRequestsProvider(space.id));
    if (contributions == null || members.isEmpty || !requests.hasValue) {
      return const _Waiting();
    }
    return _PlanForm(
      space: space,
      month: month,
      contributions: contributions,
      members: members,
    );
  }
}

class _Waiting extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: const Center(child: WaitingForSync()),
  );
}

class _PlanForm extends ConsumerStatefulWidget {
  const new({
    required this.space,
    required this.month,
    required this.contributions,
    required this.members,
  });

  final Space space;
  final BudgetMonth month;
  final Contributions contributions;
  final List<SpaceMember> members;

  @override
  ConsumerState<_PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends ConsumerState<_PlanForm> {
  final _form = GlobalKey<FormState>();
  final _need = TextEditingController();

  /// The day of the month the transfers are expected.
  late int _dueDay;

  /// How the user wants to divide the need: by income, they may have to wait
  /// for someone's.
  late ContributionMode _wished;

  /// The parts chosen one by one. They stay as they were chosen while another
  /// need is typed: each digit would round them again.
  late Map<String, Money> _chosen;
  bool _initialized = false;

  Currency get _currency => widget.contributions.currency;

  /// What the parts add up to, `null` while nothing that counts is typed.
  Money? get _amount {
    final amount = Money.tryParse(_need.text, _currency);
    return amount == null || amount.cents <= 0 ? null : amount;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final asked = ref.read(askedContributionsProvider(widget.space.id));
    final start = firstProposal(
      widget.contributions,
      members: widget.members,
      current: widget.month,
      startDay: widget.space.budgetMonthStartDay,
      arrivals: [
        for (final transfer
            in ref.read(contributionTransactionsProvider).values)
          if (widget.contributions.transfers[transfer.id]?.origin ==
              TransferOrigin.member)
            transfer.bookedAt,
      ],
      proposed: asked == null
          ? null
          : ContributionPlan.fromState(asked.payload),
    );
    _dueDay = start.dueDay;
    _wished = start.mode;
    _chosen = start.shares;
    if (start.need case final need?) _setNeed(need);
    _need.addListener(() => setState(() {}));
  }

  void _setNeed(Money need) => _need.text = need.toInputString(
    decimalSeparator: decimalSeparatorOf(context),
  );

  @override
  void dispose() {
    _need.dispose();
    super.dispose();
  }

  /// The part of each member of [need], and how it was divided.
  ({ContributionMode mode, Map<String, Money> shares}) _divide(Money need) {
    final byIncome = _wished == ContributionMode.incomeRatio
        ? splitByIncome(need, widget.members)
        : null;
    if (byIncome != null) return (mode: _wished, shares: byIncome);
    if (_wished == ContributionMode.custom) {
      final zero = Money.zero(need.currency);
      return (
        mode: _wished,
        shares: splitLike({
          // Someone may have joined or left meanwhile.
          for (final SpaceMember(:userId) in widget.members)
            userId: _chosen[userId] ?? zero,
        }, need: need),
      );
    }
    return (
      mode: ContributionMode.equal,
      shares: splitEqually(need, widget.members),
    );
  }

  void _choose(Map<String, Money> shares) => setState(() {
    _wished = ContributionMode.custom;
    _chosen = shares;
  });

  Future<void> _followIncomes(SpaceMember? mine) async {
    setState(() => _wished = ContributionMode.incomeRatio);
    if (mine != null && mine.income == null) {
      await showIncomeSheet(context, isShown: true);
    }
  }

  Future<void> _typePart(
    SpaceMember member,
    String name,
    Map<String, Money> shares,
    Money need,
  ) async {
    final l10n = context.l10n;
    final text = await askText(
      context,
      title: name,
      label: l10n.contributionPart,
      initial: shares[member.userId]!.toInputString(
        decimalSeparator: decimalSeparatorOf(context),
      ),
      action: l10n.apply,
      keyboard: const TextInputType.numberWithOptions(decimal: true),
      unit: _currency.code,
      check: (text) {
        final part = Money.tryParse(text, _currency);
        if (part == null || part.isNegative) return l10n.fieldInvalidAmount;
        return part.compareTo(need) > 0
            ? l10n.contributionPartTooBig(l10n.formatMoney(need))
            : null;
      },
    );
    if (text == null || !mounted) return;
    _choose(withShare(shares, member.userId, Money.tryParse(text, _currency)!));
  }

  Future<void> _save() async {
    final need = _amount;
    if (!_form.currentState!.validate() || need == null) return;
    final (:mode, :shares) = _divide(need);
    final saved = await ref
        .read(contributionsControllerProvider.notifier)
        .propose(mode: mode, need: need, dueDay: _dueDay, shares: shares);
    if (saved && mounted) _close();
  }

  Future<void> _stop() async {
    final l10n = context.l10n;
    final controller = ref.read(contributionsControllerProvider.notifier);
    if (!await confirmAction(
      context,
      l10n.contributionStopConfirm,
      l10n.contributionStopAction,
    )) {
      return;
    }
    if (await controller.stop() && mounted) _close();
  }

  void _close() {
    notifyAgreement(context, ref);
    closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final me = ref.watch(authUserIdProvider);
    final busy = ref.watch(contributionsControllerProvider).isLoading;
    final contributions = widget.contributions;
    final members = widget.members;
    final mine = members.where((member) => member.userId == me).firstOrNull;
    final need = _amount;
    final division = need == null ? null : _divide(need);
    final mode = division?.mode ?? _wished;
    final paid = paidBefore(widget.month, contributions.members);
    final firstDueOn = contributionDueOn(
      firstContributionMonth(
        today: ref.watch(clockProvider),
        startDay: widget.space.budgetMonthStartDay,
        dueDay: _dueDay,
        inForce: contributions.planOf(widget.month),
      ),
      startDay: widget.space.budgetMonthStartDay,
      dueDay: _dueDay,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.contributionFormTitle),
        actions: [
          if (contributions.latestPlan != null)
            IconButton(
              tooltip: l10n.contributionStop,
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : () => unawaited(_stop()),
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16).aboveNavigationBar(context),
          children: [
            AmountField(
              controller: _need,
              label: l10n.contributionNeed,
              currency: _currency,
              helperText: switch (contributions.computed) {
                final computed? => l10n.contributionNeedPlanned(
                  context.money(computed),
                ),
                null => null,
              },
            ),
            if (paid != null && paid.amount != need)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ActionChip(
                    avatar: const Icon(Icons.history),
                    label: Text(
                      l10n.contributionNeedPaid(
                        contributionMonthName(context, ref, paid.month),
                        context.money(paid.amount),
                      ),
                    ),
                    onPressed: () => _setNeed(paid.amount),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            if (members.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(l10n.contributionByIncome),
                    selected: mode == ContributionMode.incomeRatio,
                    onSelected: (_) => unawaited(_followIncomes(mine)),
                  ),
                  ChoiceChip(
                    label: Text(l10n.contributionEqual),
                    selected: mode == ContributionMode.equal,
                    onSelected: (_) =>
                        setState(() => _wished = ContributionMode.equal),
                  ),
                ],
              ),
            // Why the parts do not follow the incomes yet.
            if (_wished == ContributionMode.incomeRatio && mode != _wished)
              for (final member in members)
                if (member != mine && member.income == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      l10n.contributionIncomeUnknown(member.displayName),
                      style: muted,
                    ),
                  ),
            const SizedBox(height: 16),
            Card(
              child: Column(
                children: [
                  for (final member in members)
                    _PartTile(
                      member: member,
                      isMe: member == mine,
                      part: division?.shares[member.userId],
                      showsIncome: mode == ContributionMode.incomeRatio,
                      // Someone alone pays everything.
                      onType: need == null || members.length < 2
                          ? null
                          : (name) => unawaited(
                              _typePart(member, name, division!.shares, need),
                            ),
                    ),
                  if (need != null && division != null && members.length == 2)
                    _Balance(
                      first: members.first,
                      second: members.last,
                      need: need,
                      shares: division.shares,
                      onChanged: _choose,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(l10n.contributionDays),
              subtitle: Text(
                [
                  l10n.contributionDay(_dueDay),
                  l10n.contributionFirst(
                    l10n.formatDayOfYear(firstDueOn.month, firstDueOn.day),
                  ),
                ].join('\n'),
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final day = await chooseDay(
                  context,
                  title: l10n.contributionDays,
                  help: ref.read(jointAccountIsReadProvider)
                      ? l10n.contributionDaysHelp
                      : l10n.contributionsNotRead,
                  current: _dueDay,
                );
                if (day != null && mounted) setState(() => _dueDay = day);
              },
            ),
            const SizedBox(height: 24),
            SaveButton(
              label: me != null && changeNeedsAgreement(members, me)
                  ? l10n.contributionPropose
                  : null,
              onPressed: busy ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

/// What a member would pay each month; a touch types another amount.
class _PartTile extends StatelessWidget {
  const new({
    required this.member,
    required this.isMe,
    required this.part,
    required this.showsIncome,
    required this.onType,
  });

  final SpaceMember member;
  final bool isMe;
  final Money? part;
  final bool showsIncome;
  final void Function(String name)? onType;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final name = isMe ? l10n.spaceYou(member.displayName) : member.displayName;
    final income = member.income;
    final onType = this.onType;
    return ActionTile(
      leading: MemberAvatar.of(member),
      title: Text(name),
      subtitle: showsIncome && income != null
          ? Text(l10n.contributionIncome(context.money(income)))
          : null,
      trailing: Text(
        part == null ? '' : context.money(part!),
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      onTap: onType == null ? null : () => onType(name),
    );
  }
}

/// The need on a line between two members: the thumb gives more to one and
/// less to the other.
class _Balance extends StatelessWidget {
  const new({
    required this.first,
    required this.second,
    required this.need,
    required this.shares,
    required this.onChanged,
  });

  final SpaceMember first;
  final SpaceMember second;
  final Money need;
  final Map<String, Money> shares;
  final ValueChanged<Map<String, Money>> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Money part(double value) => partAt(value.round(), need: need);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          MemberAvatar.of(first, radius: 14),
          Expanded(
            child: Slider(
              value: shares[first.userId]!.cents.toDouble(),
              max: need.cents.toDouble(),
              semanticFormatterCallback: (value) => [
                l10n.requestSet(first.displayName, context.money(part(value))),
                l10n.requestSet(
                  second.displayName,
                  context.money(need - part(value)),
                ),
              ].join(', '),
              onChanged: (value) =>
                  onChanged(withShare(shares, first.userId, part(value))),
            ),
          ),
          MemberAvatar.of(second, radius: 14),
        ],
      ),
    );
  }
}
