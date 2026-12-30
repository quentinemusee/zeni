part of 'fake_supabase.dart';

/// The changes made without a connection, by the rules of
/// `20261230100000_offline_changes.sql` and
/// `20270102100000_offline_shared_expenses.sql`: each id is
/// taken once, and answered with the same word ever after.
extension _FakeLateChanges on FakeSupabase {
  Map<String, FakeFunction> get _lateChangeFunctions => {
    'offline_kinds': FakeFunction(
      const [],
      returns: 'array',
      (p) => const ['sort', 'split', 'balance', 'read', 'share', 'settle'],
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
    'share_expense_once': FakeFunction(
      const [
        'p_operation_id',
        'p_made_by',
        'p_transaction_id',
        'p_sharing',
        'p_seen',
      ],
      optional: const {'p_seen'},
      returns: 'string',
      (p) => _once(p, 'share', () => _shareOnce(p)),
    ),
    'record_settlement_once': FakeFunction(
      const [
        'p_operation_id',
        'p_made_by',
        'p_space_id',
        'p_from',
        'p_to',
        'p_amount_cents',
        'p_currency',
        'p_seen',
      ],
      optional: const {'p_seen'},
      returns: 'string',
      (p) => _once(p, 'settle', () => _settleOnce(p)),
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

  bool _isMember(Object? space, Object? user) => data.members.any(
    (row) => row['space_id'] == space && row['user_id'] == user,
  );

  /// `private.same_sharing`: the shares only count when [other] gives them.
  static bool _sameSharing(Row current, Row other) {
    List<String> sorted(Object? shares) => [
      for (final share in _parts(shares) ?? const <Row>[])
        if (share['amount_cents'] != 0)
          '${share['user_id']} ${share['amount_cents']}',
    ]..sort();
    return current['space_id'] == other['space_id'] &&
        current['amount_cents'] == other['amount_cents'] &&
        (other['shares'] == null ||
            sorted(current['shares']).join('\n') ==
                sorted(other['shares']).join('\n'));
  }

  String _shareOnce(Row p) {
    final id = p['p_transaction_id'];
    final wanted = p['p_sharing']! as Row;
    final seen = p['p_seen'] as Row?;
    final transaction = data.transactions
        .where((row) => row['id'] == id)
        .firstOrNull;
    if (transaction == null) return 'gone_transaction';
    final expense = data.sharedExpenses
        .where((row) => row['transaction_id'] == id)
        .firstOrNull;
    final current = <String, Object?>{
      if (expense != null) ...{
        'space_id': expense['space_id'],
        'amount_cents': expense['amount_cents'],
        'shares': expense['shared_expense_shares'],
      },
    };
    final space = wanted['space_id'];
    if (space == null) {
      if (expense == null) return 'applied';
      if (seen != null && !_sameSharing(current, seen)) return 'kept';
      _expenseFunctions['unshare_expense']!.run({'p_transaction_id': id});
      return 'applied';
    }
    if (!_isMember(space, user)) return 'gone_space';
    final shares = _parts(wanted['shares']);
    if (shares?.any((share) => !_isMember(space, share['user_id'])) ?? false) {
      return 'gone_member';
    }
    final cents = wanted['amount_cents']! as int;
    if (_sameSharing(current, {
      ...wanted,
      'shares': shares ?? DemoHousehold.equalShares(cents),
    })) {
      return 'applied';
    }
    if (seen != null && !_sameSharing(current, seen)) return 'kept';
    if (wanted['currency'] != transaction['currency']) return 'refused';
    if (expense != null) {
      if (expense['space_id'] == space && expense['amount_cents'] == cents) {
        _expenseFunctions['set_shared_expense_shares']!.run({
          'p_transaction_id': id,
          'p_shares': shares,
        });
        return 'applied';
      }
      _expenseFunctions['unshare_expense']!.run({'p_transaction_id': id});
    }
    _expenseFunctions['share_expense']!.run({
      'p_transaction_id': id,
      'p_space_id': space,
      'p_amount_cents': cents,
      'p_shares': shares,
    });
    return 'applied';
  }

  String _settleOnce(Row p) {
    final space = p['p_space_id'];
    if (!_isMember(space, user)) return 'gone_space';
    if (!_isMember(space, p['p_from']) || !_isMember(space, p['p_to'])) {
      return 'gone_member';
    }
    final seen = p['p_seen'] as List? ?? const <Object?>[];
    final others = [
      for (final row in data.settlements)
        if (row['space_id'] == space &&
            row['from_user'] == p['p_from'] &&
            row['to_user'] == p['p_to'] &&
            row['currency'] == p['p_currency'] &&
            !seen.contains(row['id']))
          row,
    ];
    if (others.any(
      (row) =>
          row['created_by'] == user &&
          row['amount_cents'] == p['p_amount_cents'],
    )) {
      return 'applied';
    }
    if (others.isNotEmpty) return 'kept';
    _expenseFunctions['record_settlement']!.run(p);
    return 'applied';
  }
}
