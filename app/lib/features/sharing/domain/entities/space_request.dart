import 'package:meta/meta.dart';

/// What a request of a shared space changes.
enum SpaceRequestKind {
  /// The combined view.
  combinedView,

  /// The shared expense mode.
  expenseMode,

  /// A budget.
  budget,

  /// A provision.
  provision,

  /// A categorization rule.
  rule,

  /// The default split of shared expenses.
  expenseSplit,

  /// The contributions to the joint account.
  contributionPlan,

  /// The main currency of the space.
  mainCurrency,

  /// Two common accounts that are the same one.
  accountMerge,
}

/// Where a request stands.
enum SpaceRequestStatus {
  /// Waiting for the other members.
  pending,

  /// Applied.
  applied,

  /// Refused by a member.
  rejected,

  /// Withdrawn.
  cancelled,

  /// Applied, then undone.
  reverted,
}

/// A change of a shared setting, and its history.
@immutable
final class SpaceRequest {
  /// Creates a request.
  const new({
    required this.id,
    required this.spaceId,
    required this.kind,
    required this.payload,
    required this.status,
    required this.createdAt,
    this.previous,
    this.createdBy,
    this.decidedBy,
    this.votes = const {},
  });

  /// The request id.
  final String id;

  /// Its space.
  final String spaceId;

  /// What it changes.
  final SpaceRequestKind kind;

  /// The state asked for.
  final Map<String, Object?> payload;

  /// The state it replaced, once applied.
  final Map<String, Object?>? previous;

  /// Where it stands.
  final SpaceRequestStatus status;

  /// Who asked for it, if still known.
  final String? createdBy;

  /// Who decided it last, if anyone.
  final String? decidedBy;

  /// When it was asked for.
  final DateTime createdAt;

  /// The answers, by user id.
  final Map<String, bool> votes;

  /// Whether it deletes something.
  bool get isDeletion => payload['deleted'] == true;

  /// Whether [userId] can undo it: an applied change that did without them
  /// (they neither asked for it nor accepted it). A combined view is asked for
  /// again instead, and merged accounts do not come apart. The server also
  /// refuses a change that another one replaced since.
  bool canBeRevertedBy(String userId) =>
      status == SpaceRequestStatus.applied &&
      kind != SpaceRequestKind.combinedView &&
      kind != SpaceRequestKind.accountMerge &&
      createdBy != userId &&
      votes[userId] != true;

  /// Whether [userId] can still answer it.
  bool awaits(String userId) =>
      status == SpaceRequestStatus.pending &&
      createdBy != userId &&
      votes[userId] != true;

  @override
  bool operator ==(Object other) =>
      other is SpaceRequest &&
      other.id == id &&
      other.status == status &&
      other.decidedBy == decidedBy &&
      other.votes.length == votes.length &&
      votes.entries.every((vote) => other.votes[vote.key] == vote.value);

  @override
  int get hashCode => Object.hash(id, status, decidedBy, votes.length);
}
