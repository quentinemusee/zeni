import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/request_text.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

/// Every change a group can be asked for, in words.
void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  const categories = {
    'c-food': Category(id: 'c-food', spaceId: 'h', nameKey: 'food'),
  };

  String read(
    SpaceRequestKind kind,
    Map<String, Object?> payload, {
    Map<String, Object?>? previous,
    Map<String, String> names = const {},
    Money? replaced,
  }) => requestText(
    l10n,
    SpaceRequest(
      id: 'r1',
      spaceId: 'h',
      kind: kind,
      payload: payload,
      previous: previous,
      status: SpaceRequestStatus.pending,
      createdAt: DateTime(2026, 12, 14),
    ),
    categories,
    names: names,
    replaced: replaced,
  );

  test('accounts that become one are both named', () {
    expect(
      read(SpaceRequestKind.accountMerge, const {
        'account_name': 'Savings',
        'into_name': 'Livret A',
      }),
      'Join “Savings” with “Livret A”: one account, for good',
    );
  });

  test('a budget is set, changed or removed', () {
    const kind = SpaceRequestKind.budget;
    const food = {'category_id': 'c-food', 'amount_cents': 30000};
    expect(read(kind, food), 'Budget Food: €300.00');
    expect(
      read(kind, food, previous: const {'amount_cents': 25000}),
      'Budget Food: €250.00 → €300.00',
    );
    // A request that waits does not know what it replaces.
    expect(
      read(kind, food, replaced: const Money.eur(28000)),
      'Budget Food: €280.00 → €300.00',
    );
    // Nothing was there before a budget that had been stopped.
    expect(
      read(
        kind,
        food,
        previous: const {'amount_cents': 25000, 'deleted': true},
      ),
      'Budget Food: €300.00',
    );
    // Its amount stays: only how it works changes.
    expect(
      read(kind, food, previous: const {'amount_cents': 30000}),
      'Budget Food: €300.00',
    );
    expect(
      read(kind, const {'category_id': 'c-food', 'deleted': true}),
      'Budget Food: removed',
    );
    expect(
      read(kind, const {'amount_cents': 190000}),
      'Budget All spending: €1,900.00',
    );
  });

  test('a yearly expense keeps its name when it is removed', () {
    const kind = SpaceRequestKind.provision;
    expect(
      read(kind, const {
        'name': 'Holidays',
        'amount_cents': 90000,
        'currency': 'EUR',
      }),
      'Yearly expense Holidays: €900.00',
    );
    expect(
      read(
        kind,
        const {'deleted': true},
        previous: const {'name': 'Holidays', 'amount_cents': 90000},
      ),
      'Yearly expense Holidays: removed',
    );
  });

  test('a rule says what it looks for and where it leads', () {
    const kind = SpaceRequestKind.rule;
    expect(
      read(kind, const {'pattern': 'CARREFOUR', 'category_id': 'c-food'}),
      'Rule “CARREFOUR”: Food',
    );
    expect(
      read(
        kind,
        const {'deleted': true},
        previous: const {'pattern': 'CARREFOUR'},
      ),
      'Rule “CARREFOUR”: removed',
    );
  });

  test('contributions tell who pays what, and when', () {
    const kind = SpaceRequestKind.contributionPlan;
    expect(
      read(
        kind,
        const {
          'mode': 'income_ratio',
          'need_cents': 100000,
          'computed_cents': 98000,
          'currency': 'EUR',
          'due_day': 5,
          'shares': <String, Object?>{'u1': 60000, 'gone': 40000},
        },
        names: const {'u1': 'Camille'},
      ),
      '€1,000.00 a month for the joint account, on day 5: '
      'Camille €600.00, A former member €400.00',
    );
    expect(
      read(kind, const {'deleted': true}),
      'No more contributions to the joint account',
    );
  });

  test('the way the group works', () {
    expect(
      read(SpaceRequestKind.combinedView, const {'enabled': true}),
      'Turn the combined view on',
    );
    const kind = SpaceRequestKind.expenseMode;
    expect(
      [
        for (final mode in ['common_balanced', 'common_unbalanced', 'ignore'])
          read(kind, {'mode': mode}),
      ],
      [
        'Common expenses: Common, with balance between members',
        'Common expenses: Common, without balance',
        'Common expenses: Ignored',
      ],
    );
    expect(
      read(SpaceRequestKind.expenseSplit, const {'split': null}),
      'Default split: Equal parts',
    );
  });

  test('every status has its word', () {
    expect(
      [
        for (final status in SpaceRequestStatus.values)
          requestStatusLabel(l10n, status),
      ],
      ['Waiting', 'Applied', 'Refused', 'Withdrawn', 'Undone'],
    );
  });
}
