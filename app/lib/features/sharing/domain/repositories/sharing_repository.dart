import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// Shared spaces: members, invitations, visibility and agreements.
abstract interface class SharingRepository {
  /// The members of [spaceId], from the cache.
  Stream<List<SpaceMember>> watchMembers(String spaceId);

  /// The requests of [spaceId], newest first, from the cache.
  Stream<List<SpaceRequest>> watchRequests(String spaceId);

  /// The levels at which accounts are shown in the user's shared spaces.
  Stream<Map<AccountVisibilityKey, AccountVisibility>> watchVisibilities();

  /// Fetches the members and requests of [spaceId] and every visibility.
  Future<Result<void, Failure>> refresh(String spaceId);

  /// Creates a shared space; returns its id.
  Future<Result<String, Failure>> createSharedSpace(String name);

  /// Renames a shared space.
  Future<Result<void, Failure>> renameSpace(String spaceId, String name);

  /// Creates an invitation to [spaceId]; returns its token.
  Future<Result<String, Failure>> createInvitation(String spaceId);

  /// What the invitation with [token] leads to.
  Future<Result<InvitationPreview, Failure>> previewInvitation(String token);

  /// Joins the space of the invitation with [token]; returns its id.
  Future<Result<String, Failure>> acceptInvitation(String token);

  /// Leaves a shared space.
  Future<Result<void, Failure>> leaveSpace(String spaceId);

  /// Shows a personal account in [spaceId] at [level]; null hides it.
  Future<Result<void, Failure>> setVisibility({
    required String accountId,
    required String spaceId,
    required AccountVisibility? level,
  });

  /// Moves an account to [spaceId].
  Future<Result<void, Failure>> moveAccount(String accountId, String spaceId);

  /// Trusts all the changes of the other members of [spaceId], or stops.
  Future<Result<void, Failure>> setTrustAll(
    String spaceId, {
    required bool trust,
  });

  /// Asks for the combined view of [spaceId], or withdraws it.
  Future<Result<void, Failure>> setCombinedView(
    String spaceId, {
    required bool enabled,
  });

  /// Asks to change the shared expense mode of [spaceId].
  Future<Result<void, Failure>> setExpenseMode(
    String spaceId,
    SharedExpenseMode mode,
  );

  /// Accepts or refuses a request.
  Future<Result<void, Failure>> respond(
    String requestId, {
    required bool accept,
  });

  /// Withdraws a request of the user.
  Future<Result<void, Failure>> cancel(String requestId);

  /// Undoes an applied change.
  Future<Result<void, Failure>> revert(String requestId);
}
