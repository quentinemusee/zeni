part of 'fake_supabase.dart';

/// A line of a file and the transaction it may be.
typedef _Pair = ({Row line, Row transaction, bool alike, int days});

/// The operations that files bring, by the rules of
/// `20261227130000_imports.sql`.
extension _FakeImports on FakeSupabase {
  Map<String, FakeFunction> get _importFunctions => {
    'preview_import': FakeFunction(
      const ['p_account_id', 'p_lines'],
      returns: 'object',
      (p) {
        final account = _importAccount(p['p_account_id']);
        final known = _knownLines(account, _lines(p));
        return {
          'known': [
            for (final MapEntry(:key, :value) in known.entries)
              {'line': key, 'transaction_id': value},
          ],
          'balance_cents': account['balance_cents'],
          'counted_until': _countedUntil(account),
        };
      },
    ),
    'import_lines': FakeFunction(
      const ['p_import_id', 'p_account_id', 'p_lines', 'p_balance_cents'],
      optional: const {'p_balance_cents'},
      returns: 'number',
      _importLines,
    ),
    'undo_import': FakeFunction(const ['p_import_id'], _undoImport),
  };

  Row _importAccount(Object? id) {
    final account = _account(id);
    if (account['is_card'] == true) {
      throw const FakePostgrestError.invalid(
        'a card has no operations of its own',
      );
    }
    return account;
  }

  /// The lines sent by the app, or an error for those no file could give: a
  /// bank may tell what it will book in the next days, not later.
  List<Row> _lines(Row p) {
    final lines = (p['p_lines']! as List).cast<Row>();
    if (lines.isEmpty || lines.length > 10000) {
      throw const FakePostgrestError.invalid('between 1 and 10,000 lines');
    }
    final today = data.today;
    final last = DemoHousehold.day(
      DateTime(today.year, today.month, today.day + 7),
    );
    for (final line in lines) {
      if (line
          case {
            'line': int(),
            'booked_at': final String day,
            'amount_cents': final int cents,
            'raw_label': String(),
          }
          when cents != 0 &&
              day.compareTo('1970-01-01') >= 0 &&
              day.compareTo(last) <= 0) {
        continue;
      }
      throw const FakePostgrestError.invalid('invalid line');
    }
    return lines;
  }

  /// The balance that comes from an import keeps the day it was counted from.
  String _countedUntil(Row account) {
    for (final done in data.imports) {
      final details = _importDetails[done['id']]!;
      if (done['account_id'] == account['id'] &&
          details.setBalanceAt == account['balance_at']) {
        return details.countedUntil;
      }
    }
    return '${account['balance_at']}'.split('T').first;
  }

  /// The transactions of [lines] that [account] already has, by line.
  Map<int, Object?> _knownLines(Row account, List<Row> lines) {
    final days = [for (final line in lines) '${line['booked_at']}']..sort();
    final pairs = <_Pair>[];
    final byAmount = <Object?, List<Row>>{};
    for (final row in data.transactions) {
      if (row['account_id'] != account['id']) continue;
      (byAmount[row['amount_cents']] ??= []).add(row);
    }
    for (final line in lines) {
      final day = DateTime.parse('${line['booked_at']}');
      final label = DemoHousehold.normalize('${line['raw_label']}');
      final name = DemoHousehold.normalize('${line['counterparty'] ?? ''}');
      for (final row in byAmount[line['amount_cents']] ?? const <Row>[]) {
        final booked = '${row['booked_at']}';
        final apart = DateTime.parse(booked).difference(day).inHours.abs();
        final known = '${row['normalized_label']}';
        final alike =
            label.length > 2 && known.contains(label) ||
            name.isNotEmpty && known.contains(name);
        final covered =
            booked.compareTo(days.first) >= 0 &&
            booked.compareTo(days.last) <= 0;
        if (apart > 4 * 24 + 1 || !alike && !covered) continue;
        pairs.add((
          line: line,
          transaction: row,
          alike: alike,
          days: (apart / 24).round(),
        ));
      }
    }
    // Those that look alike first, then the closest.
    int rankOf(_Pair pair) => (pair.alike ? 0 : 10) + pair.days;
    final known = <int, Object?>{};
    final taken = <Object?>{};
    for (final rank in Iterable<int>.generate(15)) {
      for (final pair in pairs.where((pair) => rankOf(pair) == rank)) {
        final line = pair.line['line']! as int;
        final id = pair.transaction['id'];
        if (known.containsKey(line) || !taken.add(id)) continue;
        known[line] = id;
      }
    }
    return known;
  }

  Object? _importLines(Row p) {
    final account = _importAccount(p['p_account_id']);
    final id = p['p_import_id'];
    for (final done in data.imports) {
      if (done['id'] == id) return done['added_count'];
    }
    final lines = _lines(p);
    final known = _knownLines(account, lines);
    final chosen = [
      for (final line in lines)
        if (line['choice'] == 'add' ||
            line['choice'] == 'new' && !known.containsKey(line['line']))
          line,
    ];
    if (chosen.isEmpty) return 0;
    final counted = _countedUntil(account);
    final given = p['p_balance_cents'] as int?;
    final moved = [
      for (final line in chosen)
        if ('${line['booked_at']}'.compareTo(counted) > 0)
          FakeSupabase._cents(line),
    ].fold(0, (sum, cents) => sum + cents);
    final days = [counted, for (final line in lines) '${line['booked_at']}']
      ..sort();
    // Later than any other: the server keeps the time to the microsecond.
    final moment =
        '${DemoHousehold.day(data.today)}T12:00:00.'
        '${'${data.imports.length + 1}'.padLeft(6, '0')}+00:00';
    data.imports.insert(0, {
      'id': id,
      'account_id': account['id'],
      'created_at': moment,
      'added_count': chosen.length,
    });
    // The middle of the last day of the file, never later than now nor earlier
    // than what the account knows already.
    final lastLine = ([
      for (final line in lines) '${line['booked_at']}',
    ]..sort()).last;
    final present = '${account['balance_at']}';
    final noon = '${lastLine}T12:00:00+00:00';
    final sooner = DateTime.parse(noon).isBefore(DateTime.parse(moment))
        ? noon
        : moment;
    final balanceTime = moved == 0 && given == null
        ? null
        : DateTime.parse(present).isBefore(DateTime.parse(sooner))
        ? sooner
        : present;
    _importDetails[id] = (
      setBalanceAt: balanceTime,
      countedUntil: given == null ? counted : days.last,
      transactions: {
        for (final line in chosen) _addImported('$id', account, line)['id'],
      },
      balance: account['balance_cents'],
      expected: account['expected_balance_cents'],
      balanceAt: account['balance_at'],
    );
    if (balanceTime != null) {
      final expected = account['expected_balance_cents'] as int?;
      final balance = account['balance_cents']! as int;
      account
        ..['balance_cents'] = given ?? balance + moved
        ..['expected_balance_cents'] = given != null || expected == null
            ? null
            : expected + moved
        ..['balance_at'] = balanceTime;
    }
    return chosen.length;
  }

  /// Sorts [line] as the others of its label, or leaves it to sort.
  Row _addImported(String id, Row account, Row line) {
    final label = '${line['raw_label']}';
    final space = account['owner_space_id'];
    final normalized = DemoHousehold.normalize(label);
    final categoryId = [
      for (final row in [...data.rules, ...data.transactions])
        if (row['space_id'] == space &&
            (row['pattern'] ?? row['normalized_label']) == normalized)
          row['category_id'],
    ].nonNulls.firstOrNull;
    final row = data.addTransaction(
      '$id-${line['line']}',
      '${account['id']}',
      DateTime.parse('${line['booked_at']}'),
      label,
      FakeSupabase._cents(line),
      'uncategorized',
      counterparty: line['counterparty'] as String?,
    );
    if (categoryId != null) _sortInto(row, categoryId, manual: false);
    return row;
  }

  Object? _undoImport(Row p) {
    final done = data.imports.firstWhere(
      (row) => row['id'] == p['p_import_id'],
      orElse: () => throw const FakePostgrestError.forbidden(),
    );
    final account = _importAccount(done['account_id']);
    final last = data.imports.firstWhere(
      (row) => row['account_id'] == account['id'],
    );
    if (last != done) {
      throw const FakePostgrestError.invalid(
        'only the last import can be undone',
      );
    }
    final details = _importDetails.remove(done['id'])!;
    data.transactions.removeWhere(
      (row) => details.transactions.contains(row['id']),
    );
    data.splits.removeWhere(
      (row) => details.transactions.contains(row['transaction_id']),
    );
    if (account['balance_at'] == details.setBalanceAt) {
      account
        ..['balance_cents'] = details.balance
        ..['expected_balance_cents'] = details.expected
        ..['balance_at'] = details.balanceAt;
    }
    data.imports.remove(done);
    return const _Nothing();
  }
}
