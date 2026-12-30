import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/spaces/data/space_dto.dart';

/// Reads `public.spaces` through Supabase; RLS only returns the spaces the
/// user is a member of.
class SpacesRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// Fetches every space visible to the signed-in user. A server that has no
  /// main currency yet (`42703`) gives them without one.
  Future<List<SpaceDto>> fetchAll() async {
    try {
      final rows = await _client.from('spaces').select(SpaceDto.columns);
      return rows.map(SpaceDto.fromJson).toList();
    } on PostgrestException catch (error) {
      if (error.code != '42703') rethrow;
      final rows = await _client
          .from('spaces')
          .select(SpaceDto.columnsBeforeCurrencies);
      return rows.map(SpaceDto.fromJson).toList();
    }
  }
}
