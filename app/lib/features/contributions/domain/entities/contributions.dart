import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';

/// What a joint account pays for.
enum NeedKind {
  /// A shared budget.
  budget,

  /// What a provision sets aside each month.
  provision,

  /// A regular expense that no budget covers.
  recurring,

  /// The savings of the group.
  savings,
}

/// A part of what a joint account needs each month. The item is the budget,
/// the provision or the savings goal, or the last transaction of a regular
/// expense.
typedef NeedItem = ({NeedKind kind, String itemId, Money amount});

/// Where a transfer to a joint account comes from.
enum TransferOrigin {
  /// A member, maybe one who left since.
  member,

  /// Somewhere else: a member said that it is not a contribution.
  elsewhere,

  /// One of several members, who has to say.
  unknown,

  /// A member, in another currency than the parts: it pays none.
  uncounted,
}

/// What is known of a transfer to a joint account: who sent it, the month it
/// counts in, and whether it came on top of what was asked.
typedef ContributionTransfer = ({
  String transactionId,
  TransferOrigin origin,
  String? userId,
  BudgetMonth? month,
  bool isExtra,
});

/// What a member was asked and paid in a budget month.
@immutable
final class MemberContribution {
  /// Creates a contribution.
  const new({
    required this.month,
    required this.userId,
    required this.expected,
    required this.received,
    required this.extra,
    required this.dueOn,
    required this.arrivedOn,
    required this.isLate,
  });

  /// The budget month it counts in.
  final BudgetMonth month;

  /// The member, `null` once they deleted their account.
  final String? userId;

  /// Their part, `null` when nothing was asked.
  final Money? expected;

  /// What they paid of it.
  final Money received;

  /// What they paid on top of it.
  final Money extra;

  /// The day their part is expected.
  final DateTime? dueOn;

  /// The day their part was paid, `null` while it is not.
  final DateTime? arrivedOn;

  /// Whether it should be there, as far as the account is known.
  final bool isLate;

  /// What is still to come of their part.
  Money get missing => switch (expected) {
    final expected? when arrivedOn == null => expected - received,
    _ => Money.zero(received.currency),
  };
}

/// Everything there is to know of the contributions to the joint account of a
/// group.
@immutable
final class Contributions {
  /// Creates the overview.
  const new({
    required this.plans,
    required this.need,
    required this.members,
    required this.transfers,
  });

  /// What the group agreed on, the latest first, with the first month each is
  /// in force. Without a plan, nothing is asked any more.
  final List<({BudgetMonth from, ContributionPlan? plan})> plans;

  /// What the joint account pays for each month, as the group plans it.
  final List<NeedItem> need;

  /// What each member was asked and paid, the latest month first.
  final List<MemberContribution> members;

  /// The transfers to the joint account, by transaction id.
  final Map<String, ContributionTransfer> transfers;

  /// The currency of the group, as far as it is known.
  Currency get currency =>
      need.firstOrNull?.amount.currency ??
      latestPlan?.need.currency ??
      members.firstOrNull?.received.currency ??
      Currency.eur;

  /// The last plan agreed on, which may only start next month; `null` when
  /// nothing is asked any more.
  ContributionPlan? get latestPlan => plans.firstOrNull?.plan;

  /// The plan in force in [month], if any.
  ContributionPlan? planOf(BudgetMonth month) => plans
      .where((version) => version.from.compareTo(month) <= 0)
      .firstOrNull
      ?.plan;

  /// What [need] adds up to, `null` when the group plans nothing.
  Money? get computed => need.isEmpty
      ? null
      : need.map((item) => item.amount).reduce((sum, amount) => sum + amount);

  /// What each member was asked and paid in [month].
  List<MemberContribution> of(BudgetMonth month) => [
    for (final member in members)
      if (member.month == month) member,
  ];

  /// The part of [userId] that is late, of [current] or of the month before;
  /// `null` when there is none, or once a later one was paid.
  MemberContribution? lateOf(String userId, {required BudgetMonth current}) {
    for (final part in members) {
      if (part.userId != userId) continue;
      if (part.month.compareTo(current.previous) < 0) return null;
      if (part.isLate) return part;
      if (part.arrivedOn != null) return null;
    }
    return null;
  }

  /// The transfers of the member and the month of [part]: those that pay it,
  /// or when not [counted] those in another currency.
  Iterable<String> transfersOf(
    MemberContribution part, {
    bool counted = true,
  }) => transfers.values
      .where(
        (transfer) =>
            transfer.origin ==
                (counted ? TransferOrigin.member : TransferOrigin.uncounted) &&
            transfer.userId == part.userId &&
            transfer.month == part.month,
      )
      .map((transfer) => transfer.transactionId);

  /// The transfers that several members may have sent.
  Iterable<String> get unknownTransfers => transfers.values
      .where((transfer) => transfer.origin == TransferOrigin.unknown)
      .map((transfer) => transfer.transactionId);
}
