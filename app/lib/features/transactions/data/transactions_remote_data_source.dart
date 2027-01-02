import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/features/transactions/data/transactions_dtos.dart';

/// Reads transactions, splits, categories and rules through Supabase (RLS
/// filters them) and writes through RPCs.
class TransactionsRemoteDataSource {
  /// Creates the data source.
  new(this._client);

  final SupabaseClient _client;

  /// The server returns at most this many rows per request.
  static const pageSize = 1000;

  Future<List<Map<String, dynamic>>> _all(String table, String columns) async {
    final rows = <Map<String, dynamic>>[];
    for (var from = 0; ; from += pageSize) {
      final page = await _client
          .from(table)
          .select(columns)
          .order('id')
          .range(from, from + pageSize - 1);
      rows.addAll(page);
      if (page.length < pageSize) return rows;
    }
  }

  /// Ids per request when fetching rows by id (keeps the URL short).
  static const idsPerRequest = 100;

  /// The version of every visible transaction, by id
  /// (see `public.transaction_versions`).
  Future<Map<String, int>> fetchTransactionVersions() async {
    final data = await _client.rpc<List<dynamic>>('transaction_versions');
    return {
      for (final pair in data.cast<List<dynamic>>())
        pair[0] as String: (pair[1] as num).toInt(),
    };
  }

  Future<List<Map<String, dynamic>>> _byIds(
    String table,
    String columns,
    String column,
    List<String> ids,
  ) async {
    final pages = await Future.wait([
      for (var from = 0; from < ids.length; from += idsPerRequest)
        _client
            .from(table)
            .select(columns)
            .inFilter(
              column,
              ids.sublist(from, min(from + idsPerRequest, ids.length)),
            ),
    ]);
    return [for (final page in pages) ...page];
  }

  /// Every visible transaction.
  Future<List<TransactionDto>> fetchAllTransactions() async => (await _all(
    'v_transactions',
    TransactionDto.columns,
  )).map(TransactionDto.fromJson).toList();

  /// Every visible split.
  Future<List<TransactionSplitDto>> fetchAllSplits() async => (await _all(
    'transaction_splits',
    TransactionSplitDto.columns,
  )).map(TransactionSplitDto.fromJson).toList();

  /// The visible transactions among [ids].
  Future<List<TransactionDto>> fetchTransactions(List<String> ids) async =>
      (await _byIds(
        'v_transactions',
        TransactionDto.columns,
        'id',
        ids,
      )).map(TransactionDto.fromJson).toList();

  /// The visible splits of the transactions [transactionIds].
  Future<List<TransactionSplitDto>> fetchSplits(
    List<String> transactionIds,
  ) async => (await _byIds(
    'transaction_splits',
    TransactionSplitDto.columns,
    'transaction_id',
    transactionIds,
  )).map(TransactionSplitDto.fromJson).toList();

  /// The categories of the user's spaces.
  Future<List<CategoryDto>> fetchCategories() async => (await _all(
    'categories',
    CategoryDto.columns,
  )).map(CategoryDto.fromJson).toList();

  /// The rules of the user's spaces.
  Future<List<CategorizationRuleDto>> fetchRules() async => (await _all(
    'categorization_rules',
    CategorizationRuleDto.columns,
  )).map(CategorizationRuleDto.fromJson).toList();

  /// See `public.set_transaction_category`.
  Future<int> setCategory(
    String transactionId,
    String categoryId, {
    required bool learn,
    required bool applyToPast,
  }) async => await _client.rpc<int>(
    'set_transaction_category',
    params: {
      'p_transaction_id': transactionId,
      'p_category_id': categoryId,
      'p_learn': learn,
      'p_apply_to_past': applyToPast,
    },
  );

  /// See `public.split_transaction`.
  Future<void> split(
    String transactionId,
    List<({String categoryId, int cents})> parts,
  ) => _client.rpc<void>(
    'split_transaction',
    params: {
      'p_transaction_id': transactionId,
      'p_splits': [
        for (final part in parts)
          {'category_id': part.categoryId, 'amount_cents': part.cents},
      ],
    },
  );

  /// See `public.create_category`; returns its id.
  Future<String> createCategory({
    required String spaceId,
    required String name,
    String? parentId,
    String? icon,
    String? color,
  }) => _client.rpc<String>(
    'create_category',
    params: {
      'p_space_id': spaceId,
      'p_parent_id': parentId,
      'p_name': name,
      'p_icon': icon,
      'p_color': color,
    },
  );

  /// See `public.update_category`.
  Future<void> updateCategory(
    String categoryId, {
    required String? name,
    required String? icon,
    required String? color,
  }) => _client.rpc<void>(
    'update_category',
    params: {
      'p_category_id': categoryId,
      'p_name': name,
      'p_icon': icon,
      'p_color': color,
    },
  );

  /// See `public.move_category`.
  Future<void> moveCategory(String categoryId, {required String? parentId}) =>
      _client.rpc<void>(
        'move_category',
        params: {'p_category_id': categoryId, 'p_parent_id': parentId},
      );

  /// See `public.set_category_hidden`.
  Future<void> setCategoryHidden(String categoryId, {required bool hidden}) =>
      _client.rpc<void>(
        'set_category_hidden',
        params: {'p_category_id': categoryId, 'p_hidden': hidden},
      );

  /// See `public.reorder_categories`.
  Future<void> reorderCategories(
    String spaceId,
    String? parentId,
    List<String> categoryIds,
  ) => _client.rpc<void>(
    'reorder_categories',
    params: {
      'p_space_id': spaceId,
      'p_parent_id': parentId,
      'p_category_ids': categoryIds,
    },
  );

  /// See `public.delete_category`.
  Future<void> deleteCategory(String categoryId) => _client.rpc<void>(
    'delete_category',
    params: {'p_category_id': categoryId},
  );

  /// See `public.create_categorization_rule`.
  Future<void> createRule(String spaceId, String fragment, String categoryId) =>
      _client.rpc<void>(
        'create_categorization_rule',
        params: {
          'p_space_id': spaceId,
          'p_fragment': fragment,
          'p_category_id': categoryId,
        },
      );

  /// See `public.delete_categorization_rule`.
  Future<void> deleteRule(String ruleId) => _client.rpc<void>(
    'delete_categorization_rule',
    params: {'p_rule_id': ruleId},
  );
}
