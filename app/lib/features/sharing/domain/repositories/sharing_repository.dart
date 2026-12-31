import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/common_account.dart';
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

  /// The other sources of the common accounts of the user's spaces.
  Stream<List<AccountSource>> watchAccountSources();

  /// Fetches the members and requests of [spaceId], every visibility and
  /// every account source.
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

  /// Moves a manual account to [spaceId].
  Future<Result<void, Failure>> moveAccount(String accountId, String spaceId);

  /// Marks a personal bank account as common in [spaceId]; returns the id of
  /// the common account, another one when it was the same account.
  Future<Result<String, Failure>> shareAccount(
    String accountId,
    String spaceId,
  );

  /// Says that the common account [accountId] is the same as [intoId]: they
  /// become one for good once the other members agree.
  Future<Result<void, Failure>> mergeCommonAccount(
    String accountId,
    String intoId,
  );

  /// Stops the user's bank feeding the common account [accountId].
  Future<Result<void, Failure>> unshareAccount(String accountId);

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

  /// Asks to divide the shared expenses of [spaceId] by [split] (the
  /// percentage of each member, by user id), or in equal parts when null.
  Future<Result<void, Failure>> setExpenseSplit(
    String spaceId,
    Map<String, int>? split,
  );

  /// Chooses the main currency of [spaceId], or lets it follow its current
  /// accounts again when null. A personal space changes at once; a shared one
  /// asks its members. What the space plans keeps its amounts and takes the
  /// new currency: nothing is converted.
  Future<Result<void, Failure>> setMainCurrency(
    String spaceId,
    Currency? currency,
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
