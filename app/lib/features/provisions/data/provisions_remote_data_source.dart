import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/provisions/data/provisions_dtos.dart';

/// Calls the provision functions of the server; they only see what RLS
/// shows the user.
class ProvisionsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  Future<List<Map<String, dynamic>>> _rows(
    String function,
    Map<String, Object?> params,
  ) async {
    final rows = await _client.rpc<List<dynamic>>(function, params: params);
    return rows.cast<Map<String, dynamic>>();
  }

  /// See `public.provision_progress`.
  Future<List<ProvisionProgressDto>> fetchProvisions(
    String spaceId,
    DateTime month,
  ) async => (await _rows('provision_progress', {
    'p_space_id': spaceId,
    'p_month': BudgetsRemoteDataSource.formatDate(month),
  })).map(ProvisionProgressDto.fromJson).toList();

  /// See `public.recurring_series`.
  Future<List<RecurringSeriesDto>> fetchRecurring(String spaceId) async =>
      (await _rows('recurring_series', {
        'p_space_id': spaceId,
      })).map(RecurringSeriesDto.fromJson).toList();

  /// What the members of [spaceId] stopped expecting.
  Future<List<IgnoredSeriesDto>> fetchIgnored(String spaceId) async {
    final rows = await _client
        .from('ignored_series')
        .select(IgnoredSeriesDto.columns)
        .eq('space_id', spaceId);
    return rows.map(IgnoredSeriesDto.fromJson).toList();
  }

  /// See `public.balance_header`, without its line for the accounts whose
  /// currency is not known yet: it counts nothing.
  Future<List<BalanceHeaderDto>> fetchHeader(String spaceId) async => [
    for (final row in await _rows('balance_header', {'p_space_id': spaceId}))
      if (row['currency'] != null) BalanceHeaderDto.fromJson(row),
  ];

  /// The links of the provisions of [provisionIds].
  Future<List<ProvisionMatchDto>> fetchMatches(
    List<String> provisionIds,
  ) async {
    if (provisionIds.isEmpty) return const [];
    final rows = await _client
        .from('provision_matches')
        .select(ProvisionMatchDto.columns)
        .inFilter('provision_id', provisionIds)
        .neq('kind', 'rejected');
    return rows.map(ProvisionMatchDto.fromJson).toList();
  }

  /// See `public.create_provision`.
  Future<void> createProvision({
    required String spaceId,
    required Map<String, Object?> fields,
  }) => _client.rpc<void>(
    'create_provision',
    params: {'p_space_id': spaceId, ...fields},
  );

  /// See `public.update_provision`.
  Future<void> updateProvision({
    required String provisionId,
    required Map<String, Object?> fields,
  }) => _client.rpc<void>(
    'update_provision',
    params: {'p_provision_id': provisionId, ...fields},
  );

  /// See `public.delete_provision`.
  Future<void> deleteProvision(String provisionId) => _client.rpc<void>(
    'delete_provision',
    params: {'p_provision_id': provisionId},
  );

  /// See `public.link_provision`.
  Future<void> link(String transactionId, String provisionId) =>
      _client.rpc<void>(
        'link_provision',
        params: {
          'p_transaction_id': transactionId,
          'p_provision_id': provisionId,
        },
      );

  /// See `public.ignore_recurring_series`, or
  /// `public.restore_recurring_series` when [ignored] is false.
  Future<void> setSeriesIgnored({
    required String spaceId,
    required String signature,
    required int amountCents,
    required String currency,
    required bool ignored,
  }) => _client.rpc<void>(
    ignored ? 'ignore_recurring_series' : 'restore_recurring_series',
    params: {
      'p_space_id': spaceId,
      'p_signature': signature,
      'p_amount_cents': amountCents,
      'p_currency': currency,
    },
  );

  /// See `public.unlink_provision`.
  Future<void> unlink(String transactionId) => _client.rpc<void>(
    'unlink_provision',
    params: {'p_transaction_id': transactionId},
  );
}
