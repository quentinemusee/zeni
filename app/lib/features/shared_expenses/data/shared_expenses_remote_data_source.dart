import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_dtos.dart';

/// Shared expenses through Supabase: RLS and the RPCs decide what is
/// allowed.
class SharedExpensesRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// Every shared expense the user can see.
  Future<List<SharedExpenseDto>> fetchExpenses() async {
    final rows = await _client
        .from('shared_expenses')
        .select(SharedExpenseDto.columns);
    return rows.map(SharedExpenseDto.fromJson).toList();
  }

  /// Every settlement the user can see.
  Future<List<SettlementDto>> fetchSettlements() async {
    final rows = await _client
        .from('settlements')
        .select(SettlementDto.columns)
        .order('created_at', ascending: false);
    return rows.map(SettlementDto.fromJson).toList();
  }

  /// The balance of each member of [spaceId].
  Future<List<MemberBalanceDto>> fetchBalances(String spaceId) async {
    final rows = await _client.rpc<List<dynamic>>(
      'space_balance',
      params: {'p_space_id': spaceId},
    );
    return [
      for (final row in rows)
        MemberBalanceDto.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The payments that settle [spaceId].
  Future<List<SettleTransferDto>> fetchPlan(String spaceId) async {
    final rows = await _client.rpc<List<dynamic>>(
      'space_settle_plan',
      params: {'p_space_id': spaceId},
    );
    return [
      for (final row in rows)
        SettleTransferDto.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The transfers of the user that may have paid a debt of [spaceId]. A
  /// server that does not look for them yet tells nothing.
  Future<List<DebtPaymentDto>> fetchPayments(String spaceId) async {
    try {
      final rows = await _client.rpc<List<dynamic>>(
        'settle_plan_payments',
        params: {'p_space_id': spaceId},
      );
      return [
        for (final row in rows)
          DebtPaymentDto.fromJson(row as Map<String, Object?>),
      ];
    } on PostgrestException catch (error) {
      if (error.code != 'PGRST202') rethrow;
      return const [];
    }
  }

  /// Calls [function] with [params]; returns its result.
  Future<T> call<T>(String function, Map<String, Object?> params) =>
      _client.rpc<T>(function, params: params);
}
