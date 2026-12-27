import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';

/// How a group divides what its joint account needs.
enum ContributionMode {
  /// The same part for each member.
  equal,

  /// Parts in proportion to the incomes.
  incomeRatio,

  /// Parts the members chose.
  custom,
}

/// The modes by the name the server gives them, in the plans as in the
/// requests.
const Map<String, ContributionMode> contributionModes = {
  'equal': ContributionMode.equal,
  'income_ratio': ContributionMode.incomeRatio,
  'custom': ContributionMode.custom,
};

/// Who pays what each month to the joint account of a group.
@immutable
final class ContributionPlan {
  /// Creates a plan.
  const new({
    required this.mode,
    required this.need,
    required this.computed,
    required this.dueDay,
    required this.shares,
  });

  /// The plan the server describes in [state], what a request asks for or
  /// what is in force; `null` when nothing is asked any more.
  static ContributionPlan? fromState(Map<String, Object?> state) {
    final mode = contributionModes[state['mode']];
    if (mode == null) return null;
    final currency = Currency.fromCode(state['currency']! as String);
    Money money(Object? cents) => Money((cents! as num).toInt(), currency);
    return ContributionPlan(
      mode: mode,
      need: money(state['need_cents']),
      computed: money(state['computed_cents']),
      dueDay: (state['due_day']! as num).toInt(),
      shares: {
        for (final MapEntry(:key, :value)
            in (state['shares']! as Map<String, Object?>).entries)
          key: money(value),
      },
    );
  }

  /// How [need] is divided.
  final ContributionMode mode;

  /// What the joint account needs each month.
  final Money need;

  /// What the group planned to pay when this was proposed: [need] may have
  /// been typed instead.
  final Money computed;

  /// The day of the calendar month the transfers are expected.
  final int dueDay;

  /// The part of each member, by user id.
  final Map<String, Money> shares;
}

/// The day the transfers of [month] are expected, with budget months that
/// start on [startDay], as `private.contribution_due_on` does: [dueDay] falls
/// once in each, in one calendar month or the next.
DateTime contributionDueOn(
  BudgetMonth month, {
  required int startDay,
  required int dueDay,
}) {
  final due = _dayOf(dueDay >= startDay ? month : month.next, dueDay);
  final end = _dayOf(month.next, startDay);
  final last = DateTime(end.year, end.month, end.day - 1);
  return due.isAfter(last) ? last : due;
}

/// [day] of the calendar month of [month], or its last day when it is
/// shorter.
DateTime _dayOf(BudgetMonth month, int day) {
  final last = DateTime(month.year, month.month + 1, 0).day;
  return DateTime(month.year, month.month, day < last ? day : last);
}

/// The first month a plan agreed on [today] is in force, as
/// `private.contribution_start` does: this one while its transfers are still
/// to come, with the new [dueDay] as with the one of the plan [inForce]; the
/// next one otherwise.
BudgetMonth firstContributionMonth({
  required DateTime today,
  required int startDay,
  required int dueDay,
  ContributionPlan? inForce,
}) {
  final month = BudgetMonth.containing(today, startDay: startDay);
  final day = DateTime(today.year, today.month, today.day);
  final hasPassed = [dueDay, ?inForce?.dueDay].any(
    (dueDay) => day.isAfter(
      contributionDueOn(month, startDay: startDay, dueDay: dueDay),
    ),
  );
  return hasPassed ? month.next : month;
}
