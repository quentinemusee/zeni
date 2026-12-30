part of 'fake_supabase.dart';

/// A transfer whose sender is known, and the month it counts in.
typedef _Counted = ({
  Row transaction,
  String? userId,
  BudgetMonth month,
  bool isExtra,
});

/// The contributions to the joint accounts, by the rules of
/// `20261227100000_contributions.sql` and `20270101100000_currencies.sql`.
/// Who sent a transfer is found from what
/// the user said of the one before, from the name in the label or from the
/// amount; the server also looks at the accounts it left.
extension _FakeContributions on FakeSupabase {
  Map<String, FakeFunction> get _contributionFunctions => {
    'contribution_need': FakeFunction(
      FakeSupabase._spaceMonth,
      returns: 'rows',
      (p) => [
        if (_isShared(p['p_space_id']))
          ..._need(p['p_space_id'], FakeSupabase._month(p['p_month'])),
      ],
    ),
    'contribution_months': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) => _contributionMonths(p['p_space_id']),
    ),
    'contribution_transfers': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) => _contributionTransfers(p['p_space_id']),
    ),
    'set_contribution': FakeFunction(const [
      'p_transaction_id',
      'p_user_id',
    ], _setSender),
    'propose_contributions': FakeFunction(
      const ['p_space_id', 'p_mode', 'p_need_cents', 'p_due_day', 'p_shares'],
      optional: const {'p_shares'},
      _proposePlan,
    ),
    'stop_contributions': FakeFunction(const ['p_space_id'], (p) {
      if (_planAt(p['p_space_id'], _latest) == null) {
        throw const FakePostgrestError.invalid('no contributions to stop');
      }
      return _askForPlan(p['p_space_id'], {'deleted': true});
    }),
  };

  /// A month after any plan.
  static final _latest = BudgetMonth(9999, 1);

  bool _isShared(Object? space) => _space(space)['kind'] == 'shared';

  List<String> _membersOf(Object? space) => [
    for (final member in data.members)
      if (member['space_id'] == space) '${member['user_id']}',
  ];

  // -- What the joint account needs ----------------------------------------

  List<Row> _need(Object? space, BudgetMonth month) {
    final parents = {
      for (final row in data.categories) row['id']: row['parent_id'],
    };
    final budgets = [
      for (final budget in data.budgets)
        if (budget['space_id'] == space)
          if (_version(budget, month) case final version?)
            (
              id: budget['budget_id'],
              category: budget['category_id'],
              cents: FakeSupabase._cents(version),
            ),
    ];
    final hasTotal = budgets.any((budget) => budget.category == null);
    final counted = [
      for (final budget in budgets)
        if (hasTotal
            ? budget.category == null
            : budgets.every((x) => x.category != parents[budget.category]))
          budget,
    ];
    bool isCovered(Object? category) => counted.any(
      (budget) =>
          budget.category == null ||
          budget.category == category ||
          budget.category == parents[category],
    );
    final goals = [
      for (final goal in data.goals)
        if (goal['space_id'] == space) _goal(goal, month),
    ];
    final monthly = goals.where((goal) => goal['kind'] == 'monthly');
    final items = [
      for (final budget in counted) ('budget', budget.id, budget.cents),
      for (final provision in data.provisions)
        if (provision['space_id'] == space &&
            !isCovered(provision['category_id']))
          (
            'provision',
            provision['provision_id'],
            _provision(provision, month)['share_cents']! as int,
          ),
      for (final series in _recurring(space))
        for (final row in data.transactions)
          if (FakeSupabase._cents(series) < 0 &&
              row['currency'] == _currency(space) &&
              row['account_id'] == series['account_id'] &&
              row['booked_at'] == series['last_booked_on'] &&
              row['amount_cents'] == series['amount_cents'] &&
              !isCovered(row['category_id']))
            ('recurring', row['id'], -FakeSupabase._cents(series)),
      if (monthly.isEmpty)
        for (final goal in goals)
          if ((goal['months_left']! as int) > 0)
            ('savings', goal['goal_id'], goal['monthly_effort_cents']! as int),
      for (final goal in monthly)
        ('savings', goal['goal_id'], goal['target_cents']! as int),
    ];
    const ranks = ['budget', 'provision', 'recurring', 'savings'];
    items.sort((a, b) {
      final byKind = ranks.indexOf(a.$1).compareTo(ranks.indexOf(b.$1));
      if (byKind != 0) return byKind;
      final byAmount = b.$3.compareTo(a.$3);
      return byAmount != 0 ? byAmount : '${a.$2}'.compareTo('${b.$2}');
    });
    return [
      for (final (kind, id, cents) in items)
        if (cents > 0)
          {
            'kind': kind,
            'item_id': id,
            'currency': _currency(space),
            'amount_cents': cents,
          },
    ];
  }

  // -- Plans ---------------------------------------------------------------

  Row? _planAt(Object? space, BudgetMonth month) {
    final versions = [
      for (final row in data.contributionPlans)
        if (row['space_id'] == space &&
            FakeSupabase._month(row['valid_from']).compareTo(month) <= 0)
          row,
    ]..sort((a, b) => '${a['valid_from']}'.compareTo('${b['valid_from']}'));
    final plan = versions.lastOrNull;
    return plan?['mode'] == null ? null : plan;
  }

  int _shareOf(Row plan, String? userId) =>
      (plan['shares']! as Map)[userId] as int? ?? 0;

  Object? _proposePlan(Row p) {
    final space = p['p_space_id'];
    final need = p['p_need_cents'];
    final dueDay = p['p_due_day'];
    if (!_isShared(space)) throw const FakePostgrestError.forbidden();
    if (need is! int || need <= 0 || dueDay is! int || dueDay < 1) {
      throw const FakePostgrestError.invalid('an amount and a day');
    }
    final members = _membersOf(space);
    final Map<String, int> weights;
    switch (p['p_mode']) {
      case 'custom':
        final shares = p['p_shares']! as Row;
        final cents = shares.values.cast<int>();
        if (!members.toSet().containsAll(shares.keys) ||
            cents.any((share) => share < 0) ||
            cents.reduce((sum, share) => sum + share) != need) {
          throw const FakePostgrestError.invalid('the shares do not add up');
        }
        weights = shares.cast<String, int>();
      case 'income_ratio':
        final profile = data.profiles.single;
        weights = {
          for (final member in data.members)
            if (member['space_id'] == space)
              '${member['user_id']}':
                  switch (member['user_id']) {
                    DemoHousehold.me when profile['income_visible'] != true =>
                      null,
                    DemoHousehold.me => profile['monthly_income_cents'] as int?,
                    _ => member['monthly_income_cents'] as int?,
                  } ??
                  (throw const FakePostgrestError.invalid(
                    'every member must show their income first',
                  )),
        };
      case 'equal':
        weights = {for (final member in members) member: 1};
      case final mode:
        throw FakePostgrestError('22P02', 'no mode $mode');
    }
    final shares = p['p_mode'] == 'custom'
        ? weights
        : splitNeed(
            Money(need, Currency.fromCode(_currency(space))),
            weights,
          )!.map((userId, share) => MapEntry(userId, share.cents));
    return _askForPlan(space, {
      'mode': p['p_mode'],
      'need_cents': need,
      'computed_cents': _need(
        space,
        _current(space),
      ).map(FakeSupabase._cents).fold<int>(0, (sum, cents) => sum + cents),
      'currency': _currency(space),
      'due_day': dueDay,
      'shares': <String, Object?>{...shares},
    });
  }

  /// Asks for a plan, or for the end of the last one, instead of what the
  /// members were still looking at.
  Object? _askForPlan(Object? space, Row payload) {
    for (final request in [...data.requests]) {
      if (request['space_id'] == space &&
          request['kind'] == 'contribution_plan' &&
          request['status'] == 'pending') {
        _decide(request, 'cancelled', by: DemoHousehold.me);
      }
    }
    return _changeShared(
      space,
      'contribution_plan',
      payload,
      () => _setPlan(space, payload),
    );
  }

  void _setPlan(Object? space, Row payload) {
    final startDay = _startDay(space);
    final inForce = _planAt(space, _current(space));
    final starts = firstContributionMonth(
      today: data.today,
      startDay: startDay,
      dueDay: (payload['due_day'] ?? inForce?['due_day'] ?? 31) as int,
      inForce: inForce == null ? null : ContributionPlan.fromState(inForce),
    );
    data.contributionPlans.removeWhere(
      (row) =>
          row['space_id'] == space &&
          FakeSupabase._month(row['valid_from']).compareTo(starts) >= 0,
    );
    final isStop = payload['deleted'] == true;
    if (isStop && _planAt(space, starts) == null) return;
    data.contributionPlans.add({
      'space_id': space,
      'valid_from': DemoHousehold.day(starts.key),
      for (final column in const [
        'mode',
        'need_cents',
        'computed_cents',
        'currency',
        'due_day',
        'shares',
      ])
        column: isStop ? null : payload[column],
    });
  }

  // -- What arrived --------------------------------------------------------

  static bool _covers(int received, int share) =>
      received > 0 && received + 100 > share;

  static DateTime _dayOf(Row transaction) =>
      DateTime.parse('${transaction['booked_at']}');

  /// The transactions that came first, first.
  static int _byDay(Row a, Row b) {
    final byDay = '${a['booked_at']}'.compareTo('${b['booked_at']}');
    return byDay != 0 ? byDay : '${a['id']}'.compareTo('${b['id']}');
  }

  /// The transfers whose sender is known, in the order they came: those in
  /// the currency of the shares, or when not [counted] the others.
  List<(Row, String?)> _sent(Object? space, {required bool counted}) {
    final senders = {
      for (final row in data.contributions)
        if (row['space_id'] == space && row['source'] != 'rejected')
          row['transaction_id']: row['user_id'] as String?,
    };
    return [
      for (final row in [...data.transactions]..sort(_byDay))
        if (senders.containsKey(row['id']) &&
            (row['currency'] == _currency(space)) == counted)
          (row, senders[row['id']]),
    ];
  }

  /// The transfers in another currency than the shares: they pay none, and
  /// are told in their own month.
  List<({Object? id, String? userId, BudgetMonth month})> _uncounted(
    Object? space,
  ) => [
    for (final (row, userId) in _sent(space, counted: false))
      (
        id: row['id'],
        userId: userId,
        month: BudgetMonth.containing(_dayOf(row), startDay: _startDay(space)),
      ),
  ];

  /// The month each transfer counts in, in the order they came: the first
  /// whose share its sender has not paid yet, of the month before, its own
  /// one and the next.
  List<_Counted> _ledger(Object? space) {
    final startDay = _startDay(space);
    final paid = <(String?, BudgetMonth), int>{};
    final counted = <_Counted>[];
    for (final (row, userId) in _sent(space, counted: true)) {
      final day = _dayOf(row);
      final own = BudgetMonth.containing(day, startDay: startDay);
      BudgetMonth? chosen;
      for (final (rank, month) in [
        own.previous,
        own,
        own.next,
        own.previous,
      ].indexed) {
        final plan = _planAt(space, month);
        if (plan == null) continue;
        final share = _shareOf(plan, userId);
        final due = contributionDueOn(
          month,
          startDay: startDay,
          dueDay: plan['due_day']! as int,
        );
        final late = day.difference(due).inDays;
        if (share > 0 &&
            !_covers(paid[(userId, month)] ?? 0, share) &&
            (rank != 0 || late <= 10) &&
            (rank != 2 || late >= -10)) {
          chosen = month;
          break;
        }
      }
      if (chosen != null) {
        paid.update(
          (userId, chosen),
          (cents) => cents + FakeSupabase._cents(row),
          ifAbsent: () => FakeSupabase._cents(row),
        );
      }
      counted.add((
        transaction: row,
        userId: userId,
        month: chosen ?? own,
        isExtra: chosen == null && _planAt(space, own) != null,
      ));
    }
    return counted;
  }

  List<Row> _contributionMonths(Object? space) {
    if (!_isShared(space)) return const [];
    _recognize(space);
    return _monthsOf(space);
  }

  List<Row> _monthsOf(Object? space) {
    final startDay = _startDay(space);
    final ledger = _ledger(space);
    final uncounted = _uncounted(space);
    // How far the current accounts are known: read at the bank, or for those
    // kept by hand up to their last transaction.
    final known = [
      for (final account in data.accounts)
        if (account['owner_space_id'] == space && account['kind'] == 'checking')
          if (account['connection_id'] != null)
            DateTime.parse('${account['balance_at']}'.substring(0, 10))
          else
            for (final transaction in data.transactions)
              if (transaction['account_id'] == account['id'])
                DateTime.parse('${transaction['booked_at']}'),
    ]..sort();
    final rows = <Row>[];
    var month = _current(space).next;
    for (var n = 0; n < 14; n++, month = month.previous) {
      final plan = _planAt(space, month);
      final due = plan == null
          ? null
          : contributionDueOn(
              month,
              startDay: startDay,
              dueDay: plan['due_day']! as int,
            );
      final own = [
        for (final line in ledger)
          if (line.month == month) line,
      ];
      final people = {
        for (final MapEntry(:key, :value)
            in (plan?['shares'] as Map? ?? const {}).entries)
          if ((value! as int) > 0) key as String?,
        for (final line in own) line.userId,
        for (final line in uncounted)
          if (line.month == month) line.userId,
      }.toList()..sort((a, b) => (a ?? '~').compareTo(b ?? '~'));
      for (final userId in people) {
        final share = plan == null ? 0 : _shareOf(plan, userId);
        var (received, extra) = (0, 0);
        String? arrivedOn;
        for (final line in own) {
          if (line.userId != userId) continue;
          final cents = FakeSupabase._cents(line.transaction);
          if (line.isExtra) {
            extra += cents;
            continue;
          }
          received += cents;
          if (share > 0 && _covers(received, share)) {
            arrivedOn ??= '${line.transaction['booked_at']}';
          }
        }
        final isAsked = share > 0;
        final last = due == null ? null : _workingDaysAfter(due, 2);
        rows.add({
          'month': DemoHousehold.day(month.key),
          'user_id': userId,
          'currency': _currency(space),
          'expected_cents': isAsked ? share : null,
          'received_cents': received,
          'extra_cents': extra,
          'due_on': isAsked ? DemoHousehold.day(due!) : null,
          'arrived_on': arrivedOn,
          'is_late':
              isAsked &&
              arrivedOn == null &&
              data.today.isAfter(last!) &&
              known.isNotEmpty &&
              !known.last.isBefore(last),
        });
      }
    }
    return rows;
  }

  static DateTime _workingDaysAfter(DateTime day, int count) {
    var (date, left) = (day, count);
    while (left > 0) {
      date = DateTime(date.year, date.month, date.day + 1);
      if (date.weekday <= DateTime.friday) left--;
    }
    return date;
  }

  // -- Who sent it ---------------------------------------------------------

  /// The transfers to the joint accounts of [space] nobody was found for.
  List<Row> _unknownOf(Object? space) {
    final accounts = {
      for (final account in data.accounts)
        if (account['owner_space_id'] == space &&
            account['kind'] == 'checking' &&
            account['is_card'] != true)
          account['id'],
    };
    final known = {for (final row in data.contributions) row['transaction_id']};
    final since = DateTime(
      data.today.year,
      data.today.month - 13,
      data.today.day,
    );
    return [
      for (final row in data.transactions)
        if (accounts.contains(row['account_id']) &&
            !known.contains(row['id']) &&
            row['status'] == 'booked' &&
            row['transfer_pair_id'] == null &&
            FakeSupabase._cents(row) > 0 &&
            !_dayOf(row).isBefore(since))
          row,
    ]..sort(_byDay);
  }

  /// Finds who sent what nobody was found for yet.
  void _recognize(Object? space) {
    void tell(Row transfer, Object? userId, String source) =>
        data.contributions.add({
          'transaction_id': transfer['id'],
          'space_id': space,
          'user_id': userId,
          'source': source,
        });

    final byId = {for (final row in data.transactions) row['id']: row};
    final members = [
      for (final member in data.members)
        if (member['space_id'] == space) member,
    ];
    for (final transfer in _unknownOf(space)) {
      final told = data.contributions
          .where(
            (row) =>
                row['space_id'] == space &&
                row['source'] != 'auto' &&
                byId[row['transaction_id']]?['normalized_label'] ==
                    transfer['normalized_label'],
          )
          .lastOrNull;
      if (told != null) {
        final isRejected = told['source'] == 'rejected';
        tell(transfer, told['user_id'], isRejected ? 'rejected' : 'auto');
        continue;
      }
      final words = '${transfer['normalized_label']}'.split(' ').toSet();
      final named = members.where(
        (member) => words.containsAll(
          DemoHousehold.normalize('${member['display_name']}').split(' '),
        ),
      );
      if (named.length == 1) {
        tell(transfer, named.single['user_id'], 'auto');
      }
    }
    final served = <String>{};
    for (final MapEntry(key: transfer, value: people) in _guesses(
      space,
    ).entries) {
      if (people.length == 1 && served.add(people.single)) {
        tell(byId[transfer]!, people.single, 'auto');
      }
    }
  }

  /// The members who may have sent each unknown transfer: it came around the
  /// day their share was expected, for what is missing of it.
  Map<Object?, Set<String>> _guesses(Object? space) {
    final guesses = <Object?, Set<String>>{};
    final asked = [
      for (final row in _monthsOf(space))
        if (row['due_on'] != null && row['arrived_on'] == null) row,
    ];
    for (final transfer in _unknownOf(space)) {
      for (final row in asked) {
        final due = DateTime.parse('${row['due_on']}');
        final missing =
            (row['expected_cents']! as int) - (row['received_cents']! as int);
        if (transfer['currency'] == row['currency'] &&
            _dayOf(transfer).difference(due).inDays.abs() <= 10 &&
            (missing - FakeSupabase._cents(transfer)).abs() < 100) {
          (guesses[transfer['id']] ??= {}).add('${row['user_id']}');
        }
      }
    }
    return guesses;
  }

  List<Row> _contributionTransfers(Object? space) {
    if (!_isShared(space)) return const [];
    _recognize(space);
    return [
      for (final (:transaction, :userId, :month, :isExtra) in _ledger(space))
        {
          'transaction_id': transaction['id'],
          'status': 'known',
          'user_id': userId,
          'month': DemoHousehold.day(month.key),
          'exceptional': isExtra,
        },
      for (final (:id, :userId, :month) in _uncounted(space))
        {
          'transaction_id': id,
          'status': 'uncounted',
          'user_id': userId,
          'month': DemoHousehold.day(month.key),
          'exceptional': false,
        },
      for (final row in data.contributions)
        if (row['space_id'] == space && row['source'] == 'rejected')
          {
            'transaction_id': row['transaction_id'],
            'status': 'rejected',
            'user_id': null,
            'month': null,
            'exceptional': false,
          },
      for (final id in _guesses(space).keys)
        {
          'transaction_id': id,
          'status': 'unknown',
          'user_id': null,
          'month': null,
          'exceptional': false,
        },
    ];
  }

  Object? _setSender(Row p) {
    final transfer = _transaction(p['p_transaction_id']);
    final account = _account(transfer['account_id']);
    final space = account['owner_space_id'];
    if (!_isShared(space) ||
        account['kind'] != 'checking' ||
        transfer['status'] != 'booked' ||
        transfer['transfer_pair_id'] != null ||
        FakeSupabase._cents(transfer) <= 0) {
      throw const FakePostgrestError.forbidden();
    }
    final userId = p['p_user_id'];
    if (userId != null && !_membersOf(space).contains(userId)) {
      throw const FakePostgrestError.invalid('not a member');
    }
    final byId = {for (final row in data.transactions) row['id']: row};
    data.contributions
      ..removeWhere(
        (row) =>
            row['transaction_id'] == transfer['id'] ||
            row['space_id'] == space &&
                row['source'] == 'auto' &&
                byId[row['transaction_id']]?['normalized_label'] ==
                    transfer['normalized_label'],
      )
      ..add({
        'transaction_id': transfer['id'],
        'space_id': space,
        'user_id': userId,
        'source': userId == null ? 'rejected' : 'manual',
      });
    return const _Nothing();
  }
}
