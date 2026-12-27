import 'package:freezed_annotation/freezed_annotation.dart';

part 'sharing_dtos.freezed.dart';
part 'sharing_dtos.g.dart';

/// A `public.space_member_profiles` row.
@freezed
abstract class SpaceMemberDto with _$SpaceMemberDto {
  const factory({
    required String userId,
    required String displayName,
    required String role,
    required bool trustAll,
    required DateTime joinedAt,
    String? avatarUrl,
    int? monthlyIncomeCents,
  }) = _SpaceMemberDto;

  factory fromJson(Map<String, Object?> json) => _$SpaceMemberDtoFromJson(json);
}

/// A `public.space_requests` row with its votes.
@freezed
abstract class SpaceRequestDto with _$SpaceRequestDto {
  const factory({
    required String id,
    required String spaceId,
    required String kind,
    required Map<String, Object?> payload,
    required String status,
    required DateTime createdAt,
    Map<String, Object?>? previous,
    String? createdBy,
    String? decidedBy,
    @JsonKey(name: 'space_request_votes')
    @Default(<SpaceRequestVoteDto>[])
    List<SpaceRequestVoteDto> votes,
  }) = _SpaceRequestDto;

  factory fromJson(Map<String, Object?> json) =>
      _$SpaceRequestDtoFromJson(json);

  /// The columns to select.
  static const columns =
      'id, space_id, kind, payload, previous, status, created_by, '
      'decided_by, created_at, space_request_votes(user_id, accepted)';
}

/// A `public.space_request_votes` row.
@freezed
abstract class SpaceRequestVoteDto with _$SpaceRequestVoteDto {
  const factory({required String userId, required bool accepted}) =
      _SpaceRequestVoteDto;

  factory fromJson(Map<String, Object?> json) =>
      _$SpaceRequestVoteDtoFromJson(json);
}

/// A `public.account_visibilities` row.
@freezed
abstract class AccountVisibilityDto with _$AccountVisibilityDto {
  const factory({
    required String accountId,
    required String spaceId,
    required String level,
  }) = _AccountVisibilityDto;

  factory fromJson(Map<String, Object?> json) =>
      _$AccountVisibilityDtoFromJson(json);

  /// The columns to select.
  static const columns = 'account_id, space_id, level';
}

/// A `public.account_sources` row (the columns members may read).
@freezed
abstract class AccountSourceDto with _$AccountSourceDto {
  const factory({required String accountId, required String ownerId}) =
      _AccountSourceDto;

  factory fromJson(Map<String, Object?> json) =>
      _$AccountSourceDtoFromJson(json);

  /// The columns to select.
  static const columns = 'account_id, owner_id';
}

/// A `public.invitation_preview` row.
@freezed
abstract class InvitationPreviewDto with _$InvitationPreviewDto {
  const factory({
    required String spaceId,
    required String spaceName,
    required int memberCount,
    required bool isMember,
    String? invitedBy,
  }) = _InvitationPreviewDto;

  factory fromJson(Map<String, Object?> json) =>
      _$InvitationPreviewDtoFromJson(json);
}
