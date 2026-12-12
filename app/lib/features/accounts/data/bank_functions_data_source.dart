import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/accounts/data/accounts_dtos.dart';

/// Calls the bank Edge Functions with the user's session.
class BankFunctionsDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  Future<Map<String, Object?>> _invoke(
    String function,
    Map<String, Object?> body,
  ) async {
    final response = await _client.functions.invoke(function, body: body);
    return (response.data as Map).cast<String, Object?>();
  }

  /// `bank-institutions`.
  Future<List<InstitutionDto>> listInstitutions(String country) async {
    final data = await _invoke('bank-institutions', {'country': country});
    return [
      for (final item in data['institutions']! as List)
        InstitutionDto.fromJson((item as Map).cast<String, Object?>()),
    ];
  }

  /// `bank-link`: returns the consent URL.
  Future<String> startLink({
    required String name,
    required String country,
    String? connectionId,
  }) async {
    final data = await _invoke('bank-link', {
      'name': name,
      'country': country,
      'connection_id': ?connectionId,
    });
    return data['url']! as String;
  }

  /// `bank-complete`.
  Future<void> completeLink({required String code, required String state}) =>
      _invoke('bank-complete', {'code': code, 'state': state});

  /// `bank-sync`: returns one outcome per synced connection.
  Future<List<String>> sync({String? connectionId}) async {
    final data = await _invoke('bank-sync', {'connection_id': ?connectionId});
    return [
      for (final item in data['results']! as List)
        (item as Map)['outcome']! as String,
    ];
  }

  /// `bank-unlink`.
  Future<void> unlink(String connectionId) =>
      _invoke('bank-unlink', {'connection_id': connectionId});
}
