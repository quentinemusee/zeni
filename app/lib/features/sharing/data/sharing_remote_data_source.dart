import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/sharing/data/sharing_dtos.dart';

/// Shared spaces through Supabase: RLS and the RPCs decide what is allowed.
class SharingRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// The members of [spaceId].
  Future<List<SpaceMemberDto>> fetchMembers(String spaceId) async {
    final rows = await _client.rpc<List<dynamic>>(
      'space_member_profiles',
      params: {'p_space_id': spaceId},
    );
    return [
      for (final row in rows)
        SpaceMemberDto.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The requests of [spaceId] with their votes.
  Future<List<SpaceRequestDto>> fetchRequests(String spaceId) async {
    final rows = await _client
        .from('space_requests')
        .select(SpaceRequestDto.columns)
        .eq('space_id', spaceId)
        .order('created_at', ascending: false)
        .limit(200);
    return rows.map(SpaceRequestDto.fromJson).toList();
  }

  /// Every visibility of the user's shared spaces.
  Future<List<AccountVisibilityDto>> fetchVisibilities() async {
    final rows = await _client
        .from('account_visibilities')
        .select(AccountVisibilityDto.columns);
    return rows.map(AccountVisibilityDto.fromJson).toList();
  }

  /// The other sources of the common accounts of the user's spaces.
  Future<List<AccountSourceDto>> fetchAccountSources() async {
    final rows = await _client
        .from('account_sources')
        .select(AccountSourceDto.columns);
    return rows.map(AccountSourceDto.fromJson).toList();
  }

  /// The preview of the invitation with [token].
  Future<InvitationPreviewDto> previewInvitation(String token) async {
    final rows = await _client.rpc<List<dynamic>>(
      'invitation_preview',
      params: {'p_token': token},
    );
    return InvitationPreviewDto.fromJson(rows.single as Map<String, Object?>);
  }

  /// Calls [function] with [params]; returns its result.
  Future<T> call<T>(String function, Map<String, Object?> params) =>
      _client.rpc<T>(function, params: params);
}
