import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/shared_expenses/presentation/shared_expense_section.dart';

/// The icon of everything about the contributions: several ways into one.
const IconData contributionIcon = Icons.call_merge;

/// The name of [month], seen from today: `décembre`, `janvier 2027`. To call
/// from `build`.
String contributionMonthName(
  BuildContext context,
  WidgetRef ref,
  BudgetMonth month,
) => context.l10n.formatMonth(
  DateTime(month.year, month.month),
  ref.watch(clockProvider),
);

/// The name of the member who pays a contribution, even once they deleted
/// their account. To call from `build`.
String contributorName(
  WidgetRef ref,
  AppLocalizations l10n,
  String spaceId,
  String? userId,
) => userId == null
    ? l10n.requestFormerMember
    : memberName(ref, l10n, spaceId, userId);

/// What is still owed of [expected] since [dueOn], once [received] came.
String contributionDueText(
  BuildContext context, {
  required Money expected,
  required Money received,
  required DateTime dueOn,
}) {
  final l10n = context.l10n;
  final date = l10n.formatShortDate(dueOn);
  return received.isZero
      ? l10n.contributionDue(context.money(expected), date)
      : l10n.contributionMissing(context.money(expected - received), date);
}

/// Where the [part] of a member stands, in words; empty for what they paid
/// while nothing was asked.
String contributionStatus(BuildContext context, MemberContribution part) {
  final l10n = context.l10n;
  final MemberContribution(:received, :extra, :dueOn, :arrivedOn) = part;
  return [
    if (arrivedOn != null)
      l10n.contributionArrived(l10n.formatShortDate(arrivedOn))
    else if (dueOn != null)
      if (!received.isZero)
        l10n.contributionMissing(
          context.money(part.missing),
          l10n.formatShortDate(dueOn),
        )
      else if (part.isLate)
        l10n.contributionLate(l10n.formatShortDate(dueOn))
      else
        l10n.contributionExpected(l10n.formatShortDate(dueOn)),
    if (!extra.isZero) l10n.contributionExtra(context.money(extra)),
  ].join(' · ');
}

/// How the contributions of the group shown stand, in one line: what waits,
/// who is late, or how many arrived. To call from `build`.
String contributionsSummary(
  BuildContext context,
  WidgetRef ref,
  Contributions contributions,
  String spaceId,
) {
  final l10n = context.l10n;
  if (ref.watch(askedContributionsProvider(spaceId)) != null) {
    return l10n.contributionsAsked;
  }
  final month = ref.watch(contributionMonthProvider);
  final plan = month == null ? null : contributions.planOf(month);
  if (month == null || plan == null) return l10n.contributionsHint;
  if (!ref.watch(contributionsAreSeenProvider(month))) {
    return l10n.contributionsMonthly(context.money(plan.need), plan.dueDay);
  }
  final parts = [
    for (final part in contributions.of(month))
      if (part.expected != null) part,
  ];
  final late = [
    for (final part in parts)
      if (part.isLate) contributorName(ref, l10n, spaceId, part.userId),
  ];
  if (late.isNotEmpty) return l10n.contributionsLate(late.join(', '));
  final name = contributionMonthName(context, ref, month);
  return month == ref.watch(currentBudgetMonthProvider)
      ? l10n.contributionsArrived(
          name.capitalized,
          parts.where((part) => part.arrivedOn != null).length,
          parts.length,
        )
      : l10n.contributionsFrom(name, context.money(plan.need));
}
