import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/files/data/imports_dtos.dart';

/// The imports through Supabase: RLS and the RPCs decide what is allowed.
class ImportsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// The imports of the user's accounts, the last one first; `null` when the
  /// server does not know about imports yet.
  Future<List<AccountImportDto>?> fetch() async {
    try {
      final rows = await _client
          .from('account_imports')
          .select(AccountImportDto.columns)
          .order('created_at', ascending: false);
      return rows.map(AccountImportDto.fromJson).toList();
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST205') return null;
      rethrow;
    }
  }

  /// See `public.preview_import`.
  Future<ImportPreviewDto> preview(
    String accountId,
    List<Map<String, Object?>> lines,
  ) async => ImportPreviewDto.fromJson(
    await _client.rpc<Map<String, dynamic>>(
      'preview_import',
      params: {'p_account_id': accountId, 'p_lines': lines},
    ),
  );

  /// See `public.import_lines`; returns how many operations it added.
  Future<int> importLines(
    String importId,
    String accountId,
    List<Map<String, Object?>> lines, {
    int? balanceCents,
  }) async => await _client.rpc<int>(
    'import_lines',
    params: {
      'p_import_id': importId,
      'p_account_id': accountId,
      'p_lines': lines,
      'p_balance_cents': ?balanceCents,
    },
  );

  /// See `public.undo_import`.
  Future<void> undo(String importId) =>
      _client.rpc<void>('undo_import', params: {'p_import_id': importId});
}
