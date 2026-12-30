import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';

/// Sends the changes kept on the phone through the functions of
/// `20261230100000_offline_changes.sql` and
/// `20270102100000_offline_shared_expenses.sql`: each takes the
/// id of a change once, and answers a word.
class LateChangesRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// The kinds of change the server takes late; none for a server that does
  /// not know the question yet.
  Future<List<String>> offlineKinds() async {
    try {
      final kinds = await _client.rpc<List<dynamic>>('offline_kinds');
      return kinds.cast<String>();
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202') return const [];
      rethrow;
    }
  }

  /// See `public.sort_transaction_once`.
  Future<String> sort(String id, String madeBy, SortChange change) =>
      _client.rpc<String>(
        'sort_transaction_once',
        params: {
          'p_operation_id': id,
          'p_made_by': madeBy,
          'p_transaction_id': change.transactionId,
          'p_category_id': change.categoryId,
          'p_apply_to_past': change.applyToPast,
          'p_seen': Change.partsToJson(change.seen),
        },
      );

  /// See `public.split_transaction_once`.
  Future<String> split(String id, String madeBy, SplitChange change) =>
      _client.rpc<String>(
        'split_transaction_once',
        params: {
          'p_operation_id': id,
          'p_made_by': madeBy,
          'p_transaction_id': change.transactionId,
          'p_splits': Change.partsToJson(change.parts),
          'p_seen': Change.partsToJson(change.seen),
        },
      );

  /// See `public.set_manual_balance_once`.
  Future<String> balance(
    String id,
    String madeBy,
    BalanceChange change,
    DateTime madeAt,
  ) => _client.rpc<String>(
    'set_manual_balance_once',
    params: {
      'p_operation_id': id,
      'p_made_by': madeBy,
      'p_account_id': change.accountId,
      'p_balance_cents': change.balance.cents,
      'p_seen_cents': change.seenCents,
      'p_seen_at': madeAt.toUtc().toIso8601String(),
    },
  );

  /// See `public.share_expense_once`.
  Future<String> share(String id, String madeBy, ShareChange change) =>
      _client.rpc<String>(
        'share_expense_once',
        params: {
          'p_operation_id': id,
          'p_made_by': madeBy,
          'p_transaction_id': change.transactionId,
          'p_sharing': {
            ...change.wanted.toJson(),
            if (change.wanted.isShared) 'currency': change.currency.code,
          },
          'p_seen': change.seen?.toJson(),
        },
      );

  /// See `public.record_settlement_once`.
  Future<String> settle(String id, String madeBy, SettleChange change) =>
      _client.rpc<String>(
        'record_settlement_once',
        params: {
          'p_operation_id': id,
          'p_made_by': madeBy,
          'p_space_id': change.spaceId,
          'p_from': change.fromUser,
          'p_to': change.toUser,
          'p_amount_cents': change.amount.cents,
          'p_currency': change.amount.currency.code,
          'p_seen': change.seen,
        },
      );

  /// See `public.mark_notifications_read`: safe late, and twice.
  Future<void> read(ReadChange change) => _client.rpc<void>(
    'mark_notifications_read',
    params: {'p_until': change.until.toUtc().toIso8601String()},
  );
}
