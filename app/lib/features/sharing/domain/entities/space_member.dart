import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// A member of a space.
@immutable
final class SpaceMember {
  /// Creates a member.
  const new({
    required this.userId,
    required this.displayName,
    required this.isOwner,
    required this.trustAll,
    required this.joinedAt,
    this.avatarUrl,
    this.income,
  });

  /// The member's user id.
  final String userId;

  /// The member's name.
  final String displayName;

  /// The member's picture, if any.
  final String? avatarUrl;

  /// Whether the member owns the space.
  final bool isOwner;

  /// Whether the changes other members propose apply without waiting for
  /// this member.
  final bool trustAll;

  /// When the member joined.
  final DateTime joinedAt;

  /// Their monthly income, `null` unless they show it. The user always sees
  /// their own.
  final Money? income;

  /// The same member with another [income].
  SpaceMember withIncome(Money? income) => SpaceMember(
    userId: userId,
    displayName: displayName,
    avatarUrl: avatarUrl,
    isOwner: isOwner,
    trustAll: trustAll,
    joinedAt: joinedAt,
    income: income,
  );

  @override
  bool operator ==(Object other) =>
      other is SpaceMember &&
      other.userId == userId &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl &&
      other.isOwner == isOwner &&
      other.trustAll == trustAll &&
      other.joinedAt == joinedAt &&
      other.income == income;

  @override
  int get hashCode => Object.hash(
    userId,
    displayName,
    avatarUrl,
    isOwner,
    trustAll,
    joinedAt,
    income,
  );
}

/// Whether a change [authorId] makes in a space of [members] waits for
/// another member: one who neither trusts all nor is the author.
bool changeNeedsAgreement(List<SpaceMember> members, String authorId) =>
    members.any((member) => member.userId != authorId && !member.trustAll);
