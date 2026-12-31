import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/accounts/data/accounts_dtos.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';

/// Reads accounts, connections and net worth through Supabase (RLS filters
/// them) and writes manual accounts through RPCs.
class AccountsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// The visible accounts, with the payment cards some banks expose as
  /// accounts (for their transactions), without the bank accounts whose
  /// currency is not known yet.
  Future<List<AccountDto>> fetchAccounts() async {
    final rows = await _client
        .from('accounts')
        .select(AccountDto.columns)
        .not('currency', 'is', null);
    return rows.map(AccountDto.fromJson).toList();
  }

  /// The user's bank connections.
  Future<List<BankConnectionDto>> fetchConnections() async {
    final rows = await _client
        .from('bank_connections')
        .select(BankConnectionDto.columns);
    return rows.map(BankConnectionDto.fromJson).toList();
  }

  /// The net worth lines.
  Future<List<NetWorthDto>> fetchNetWorth() async {
    final rows = await _client.from('v_net_worth').select(NetWorthDto.columns);
    return rows.map(NetWorthDto.fromJson).toList();
  }

  /// The net worth of the spaces that hold something to convert; none from a
  /// server that does not convert yet.
  Future<List<ConvertedNetWorthDto>> fetchConvertedNetWorth() async {
    try {
      final rows = await _client
          .from('v_converted_net_worth')
          .select(ConvertedNetWorthDto.columns);
      return rows.map(ConvertedNetWorthDto.fromJson).toList();
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST205') return const [];
      rethrow;
    }
  }

  /// Creates a manual account; returns its id.
  Future<String> createManualAccount({
    required String spaceId,
    required String name,
    required AccountKind kind,
    required int balanceCents,
    required String currency,
    String? institutionName,
  }) async => await _client.rpc<String>(
    'create_manual_account',
    params: {
      'p_space_id': spaceId,
      'p_name': name,
      'p_kind': kind.name,
      'p_balance_cents': balanceCents,
      'p_currency': currency,
      'p_institution_name': institutionName,
    },
  );

  /// Updates a manual account.
  Future<void> updateManualAccount({
    required String accountId,
    required String name,
    required AccountKind kind,
    required int balanceCents,
    String? institutionName,
  }) => _client.rpc<void>(
    'update_manual_account',
    params: {
      'p_account_id': accountId,
      'p_name': name,
      'p_kind': kind.name,
      'p_balance_cents': balanceCents,
      'p_institution_name': institutionName,
    },
  );

  /// Deletes a manual account.
  Future<void> deleteManualAccount(String accountId) => _client.rpc<void>(
    'delete_manual_account',
    params: {'p_account_id': accountId},
  );

  /// Changes the kind of an account.
  Future<void> setAccountKind(String accountId, AccountKind kind) =>
      _client.rpc<void>(
        'set_account_kind',
        params: {'p_account_id': accountId, 'p_kind': kind.name},
      );
}
