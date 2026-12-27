import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/domain/usecases/split_need.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';

/// Why a plan no longer fits.
enum ContributionAdvice {
  /// Someone joined or left: the parts miss one, or no longer add up.
  members,

  /// The group plans to pay noticeably more, or less.
  need,

  /// The incomes the parts follow changed.
  incomes,
}

/// Why the members should divide the need again, `null` when [plan] still
/// fits [members] and what the group plans to pay now, [computed].
ContributionAdvice? adviceOn(
  ContributionPlan plan, {
  required Money? computed,
  required List<SpaceMember> members,
}) {
  final total = plan.shares.values.fold(
    Money.zero(plan.need.currency),
    (sum, share) => sum + share,
  );
  if (total != plan.need ||
      !members.every((member) => plan.shares.containsKey(member.userId))) {
    return ContributionAdvice.members;
  }
  if (computed != null && _isFar(computed, from: plan)) {
    return ContributionAdvice.need;
  }
  if (plan.mode != ContributionMode.incomeRatio) return null;
  final shares = splitByIncome(plan.need, members);
  return shares == null ||
          shares.entries.every((share) => plan.shares[share.key] == share.value)
      ? null
      : ContributionAdvice.incomes;
}

/// Whether [computed] moved by ten euros and by a twentieth of the need since
/// [from] was proposed: less is not worth asking everyone again.
bool _isFar(Money computed, {required ContributionPlan from}) {
  if (computed.currency != from.computed.currency) return false;
  final change = (computed - from.computed).cents.abs();
  return change >= _ten && change * 20 >= from.need.cents;
}

const _ten = 1000;

/// [amount] up to the next ten euros: people order transfers of round amounts.
Money roundedUp(Money amount) =>
    Money((amount.cents + _ten - 1) ~/ _ten * _ten, amount.currency);

/// What the members paid together, whatever was asked, in the last month
/// before [current] in which they did; `null` when there is none.
({BudgetMonth month, Money amount})? paidBefore(
  BudgetMonth current,
  List<MemberContribution> members,
) {
  final paid = [
    for (final part in members)
      if (part.month.compareTo(current) < 0 &&
          !(part.received + part.extra).isZero)
        part,
  ];
  return paid.isEmpty
      ? null
      : (
          month: paid.first.month,
          amount: paid
              .where((part) => part.month == paid.first.month)
              .map((part) => part.received + part.extra)
              .reduce((sum, amount) => sum + amount),
        );
}

/// The day of the month transfers usually arrive, from the days the last ones
/// did. Of the most frequent ones, the earliest: weekends only delay them.
int? usualDay(Iterable<DateTime> arrivals) {
  final counts = <int, int>{};
  for (final arrival in arrivals) {
    counts[arrival.day] = (counts[arrival.day] ?? 0) + 1;
  }
  int? usual;
  for (final MapEntry(key: day, value: count) in counts.entries) {
    final most = counts[usual] ?? 0;
    if (count > most || (count == most && day < usual!)) usual = day;
  }
  return usual;
}

/// What the form that divides the need starts with; without a need, nothing
/// tells what the joint account pays for.
typedef ContributionStart = ({
  ContributionMode mode,
  Money? need,
  int dueDay,
  Map<String, Money> shares,
});

/// What to propose first to [members]: what one of them already [proposed],
/// or what they agreed on last, with a need that no longer fits brought up to
/// date. Otherwise what the group plans to pay, by income when everyone shows
/// theirs, on the day the transfers usually arrive, or else when the month
/// starts, on [startDay].
ContributionStart firstProposal(
  Contributions contributions, {
  required List<SpaceMember> members,
  required BudgetMonth current,
  required int startDay,
  required Iterable<DateTime> arrivals,
  ContributionPlan? proposed,
}) {
  final plan = proposed ?? contributions.latestPlan;
  final computed = contributions.computed;
  final need =
      plan == null ||
          adviceOn(plan, computed: computed, members: members) ==
              ContributionAdvice.need
      ? computed == null
            ? paidBefore(current, contributions.members)?.amount
            : roundedUp(computed)
      : plan.need;
  final byIncome = need == null ? null : splitByIncome(need, members);
  final mode = switch (plan?.mode) {
    // Parts chosen for other members mean nothing any more.
    ContributionMode.custom
        when adviceOn(plan!, computed: null, members: members) == null =>
      ContributionMode.custom,
    ContributionMode.equal => ContributionMode.equal,
    _ when byIncome != null => ContributionMode.incomeRatio,
    _ => ContributionMode.equal,
  };
  return (
    mode: mode,
    need: need,
    dueDay: plan?.dueDay ?? usualDay(arrivals) ?? startDay,
    shares: switch (mode) {
      _ when need == null => const {},
      ContributionMode.custom => splitLike(plan!.shares, need: need),
      ContributionMode.incomeRatio => byIncome!,
      ContributionMode.equal => splitEqually(need, members),
    },
  );
}
