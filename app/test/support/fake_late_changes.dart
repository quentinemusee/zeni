part of 'fake_supabase.dart';

/// The changes made without a connection, by the rules of
/// `20261230100000_offline_changes.sql`: each id is taken once, and answered
/// with the same word ever after.
extension _FakeLateChanges on FakeSupabase {
  Map<String, FakeFunction> get _lateChangeFunctions => {
    'offline_kinds': FakeFunction(
      const [],
      returns: 'array',
      (p) => const ['sort', 'split', 'balance', 'read'],
    ),
    'sort_transaction_once': FakeFunction(
      const [
        'p_operation_id',
        'p_made_by',
        'p_transaction_id',
        'p_category_id',
        'p_apply_to_past',
        'p_seen',
      ],
      optional: const {'p_apply_to_past', 'p_seen'},
      returns: 'string',
      (p) => _once(p, 'sort', () => _sortOnce(p)),
    ),
    'split_transaction_once': FakeFunction(
      const [
        'p_operation_id',
        'p_made_by',
        'p_transaction_id',
        'p_splits',
        'p_seen',
      ],
      optional: const {'p_seen'},
      returns: 'string',
      (p) => _once(p, 'split', () => _splitOnce(p)),
    ),
    'set_manual_balance_once': FakeFunction(
      const [
        'p_operation_id',
        'p_made_by',
        'p_account_id',
        'p_balance_cents',
        'p_seen_cents',
        'p_seen_at',
      ],
      optional: const {'p_seen_cents', 'p_seen_at'},
      returns: 'string',
      (p) => _once(p, 'balance', () => _balanceOnce(p)),
    ),
  };

  /// Does [change] unless its id was taken, and answers its word.
  String _once(Row p, String kind, String Function() change) {
    if (p['p_made_by'] != user) return 'not_yours';
    final id = '$user ${p['p_operation_id']}';
    if (appliedChanges[id] case (kind: final known, :final word)) {
      if (known != kind) {
        throw const FakePostgrestError.invalid(
          'this id belongs to another kind of change',
        );
      }
      return word;
    }
    final word = change();
    appliedChanges[id] = (kind: kind, word: word);
    return word;
  }

  /// The parts of [transaction] in its space, and whether a member chose
  /// them. The fake keeps no source by part: a transaction sorted by hand
  /// holds a part chosen by hand.
  (List<Row>, {bool manual}) _currentParts(Row transaction) => (
    [
      for (final split in data.splits)
        if (split['transaction_id'] == transaction['id'] &&
            split['space_id'] == transaction['space_id'])
          split,
    ],
    manual: transaction['manually_categorized'] == true,
  );

  /// `private.same_parts`: the amounts only count when [other] tells them
  /// all.
  static bool _sameParts(List<Row> current, List<Row> other) {
    final whole = other.every((part) => part['amount_cents'] != null);
    List<String> sorted(List<Row> parts) => [
      for (final part in parts)
        if (whole)
          '${part['category_id']} ${part['amount_cents']}'
        else
          '${part['category_id']}',
    ]..sort();
    return sorted(current).join('\n') == sorted(other).join('\n');
  }

  bool _isCategoryOf(Object? space, Object? id) =>
      data.categories.any((row) => row['id'] == id && row['space_id'] == space);

  static List<Row>? _parts(Object? json) => (json as List?)?.cast<Row>();

  String _sortOnce(Row p) {
    final transaction = data.transactions
        .where((row) => row['id'] == p['p_transaction_id'])
        .firstOrNull;
    if (transaction == null) return 'gone_transaction';
    if (!_isCategoryOf(transaction['space_id'], p['p_category_id'])) {
      return 'gone_category';
    }
    final (parts, :manual) = _currentParts(transaction);
    final wanted = [
      <String, Object?>{'category_id': p['p_category_id']},
    ];
    final already = manual && _sameParts(parts, wanted);
    // The past is still to reach, as online.
    if (already && p['p_apply_to_past'] != true) return 'applied';
    final seen = _parts(p['p_seen']);
    if (!already && seen != null && manual && !_sameParts(parts, seen)) {
      return 'kept';
    }
    try {
      _setCategory({
        'p_transaction_id': p['p_transaction_id'],
        'p_category_id': p['p_category_id'],
        'p_learn': true,
        'p_apply_to_past': p['p_apply_to_past'] ?? false,
      });
    } on FakePostgrestError catch (error) {
      if (error.code != '22023') rethrow;
      return 'refused';
    }
    return 'applied';
  }

  String _splitOnce(Row p) {
    final transaction = data.transactions
        .where((row) => row['id'] == p['p_transaction_id'])
        .firstOrNull;
    if (transaction == null) return 'gone_transaction';
    final wanted = _parts(p['p_splits'])!;
    for (final part in wanted) {
      if (!_isCategoryOf(transaction['space_id'], part['category_id'])) {
        return 'gone_category';
      }
    }
    final whole = wanted.every((part) => part['amount_cents'] != null);
    final (parts, :manual) = _currentParts(transaction);
    if (whole && manual && _sameParts(parts, wanted)) return 'applied';
    final seen = _parts(p['p_seen']);
    if (seen != null && manual && !_sameParts(parts, seen)) return 'kept';
    try {
      _split({'p_transaction_id': p['p_transaction_id'], 'p_splits': wanted});
    } on FakePostgrestError catch (error) {
      if (error.code != '22023') rethrow;
      return 'refused';
    }
    return 'applied';
  }

  String _balanceOnce(Row p) {
    final account = data.accounts
        .where((row) => row['id'] == p['p_account_id'])
        .firstOrNull;
    if (account == null) return 'gone_account';
    // A bank now tells its balance.
    if (account['connection_id'] != null) return 'refused';
    if (account['balance_cents'] == p['p_balance_cents']) return 'applied';
    final seen = p['p_seen_cents'];
    if (seen != null && account['balance_cents'] != seen) return 'kept';
    account['balance_cents'] = p['p_balance_cents'];
    return 'applied';
  }
}
