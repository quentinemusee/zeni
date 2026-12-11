import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/spaces/data/space_dto.dart';

/// Reads `public.spaces` through Supabase; RLS only returns the spaces the
/// user is a member of.
class SpacesRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// Fetches every space visible to the signed-in user.
  Future<List<SpaceDto>> fetchAll() async {
    final rows = await _client.from('spaces').select(SpaceDto.columns);
    return rows.map(SpaceDto.fromJson).toList();
  }
}
