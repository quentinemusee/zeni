import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/auth/data/profile_dto.dart';

/// Reads and writes `public.profiles` through Supabase (RLS applies).
class ProfileRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// Fetches the profile of [userId]; throws if it is not visible.
  Future<ProfileDto> fetch(String userId) async {
    final row = await _client
        .from('profiles')
        .select(ProfileDto.columns)
        .eq('id', userId)
        .single();
    return ProfileDto.fromJson(row);
  }

  /// Sets the name of [userId].
  Future<void> updateName(String userId, String name) =>
      _client.from('profiles').update({'display_name': name}).eq('id', userId);

  /// Sets the interface language of [userId] (`null` = device language).
  Future<void> updateLocale(String userId, String? locale) =>
      _client.from('profiles').update({'locale': locale}).eq('id', userId);

  /// Sets the monthly income of [userId] and whether others see it.
  Future<void> updateIncome(
    String userId,
    int? cents, {
    required bool isShown,
  }) => _client
      .from('profiles')
      .update({'monthly_income_cents': cents, 'income_visible': isShown})
      .eq('id', userId);
}
