import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home/presentation/home_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

import '../../helpers/fakes.dart';

AccountTransaction tx(String id, DateTime day, {String category = 'unc'}) =>
    AccountTransaction(
      id: id,
      accountId: 'a1',
      spaceId: 's1',
      bookedAt: day,
      amount: const Money.eur(-1000),
      rawLabel: id,
      normalizedLabel: id,
      categoryId: category,
    );

void main() {
  final transactions = [
    tx('dec1', DateTime(2026, 12, 3)),
    tx('dec2', DateTime(2026, 12, 9)),
    tx('decSorted', DateTime(2026, 12, 4), category: 'food'),
    tx('nov1', DateTime(2026, 11, 20)),
    tx('jul1', DateTime(2026, 7, 2)),
  ];
  const categories = [
    Category(
      id: 'unc',
      spaceId: 's1',
      name: 'Uncategorized',
      systemKind: CategorySystemKind.uncategorized,
    ),
    Category(id: 'food', spaceId: 's1', name: 'Food'),
  ];

  late StreamController<Space?> spaces;

  Future<ProviderContainer> container({bool spaceKnown = true}) async {
    spaces = StreamController<Space?>.broadcast();
    addTearDown(spaces.close);
    final container = ProviderContainer(
      overrides: [
        ...sharingOverrides(),
        transactionsProvider.overrideWith((ref) => Stream.value(transactions)),
        categoriesProvider.overrideWith((ref) => Stream.value(categories)),
        cachedAccountsProvider.overrideWith((ref) => Stream.value(const [])),
        currentSpaceProvider.overrideWith((ref) => spaces.stream),
        currentBudgetMonthProvider.overrideWithValue(BudgetMonth(2026, 12)),
        clockProvider.overrideWithValue(DateTime(2026, 12, 16)),
        translationsProvider.overrideWithValue(
          lookupAppLocalizations(const Locale('en')),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
      ..listen(sortCountsProvider, (_, _) {})
      ..listen(transactionsInViewProvider, (_, _) {});
    if (spaceKnown) {
      spaces.add(const Space(id: 's1', kind: SpaceKind.personal));
      await container.read(currentSpaceProvider.future);
      await container.read(transactionsProvider.future);
      await container.read(categoriesProvider.future);
    }
    return container;
  }

  test('counts what is to sort, this month and before', () async {
    final c = await container();
    expect(c.read(sortCountsProvider), (thisMonth: 2, older: 2));
    expect(
      [for (final t in c.read(transactionsToSortProvider)) t.id],
      ['dec1', 'dec2', 'nov1', 'jul1'],
    );
  });

  test('counts nothing until the month is known', () async {
    final c = await container(spaceKnown: false);
    expect(c.read(sortCountsProvider), (thisMonth: 0, older: 0));
    // Nor does it show every date instead of a month.
    expect(c.read(transactionsInViewProvider), isEmpty);
  });

  group('TransactionFilterState', () {
    List<String> shown(ProviderContainer c) => [
      for (final transaction in c.read(transactionsInViewProvider))
        transaction.id,
    ];

    test('moves along the months', () async {
      final c = await container();
      final state = c.read(transactionFilterStateProvider.notifier);
      expect(shown(c), ['dec1', 'dec2', 'decSorted']);
      state.move(-1);
      expect(shown(c), ['nov1']);
      state.showSpan(PeriodSpan.semester);
      expect(shown(c), hasLength(5));
      state.showMonth(BudgetMonth(2026, 7));
      expect(shown(c), ['jul1']);
      // Out of a search, choosing the month again changes nothing.
      state.showMonth(BudgetMonth(2026, 7));
      expect(shown(c), ['jul1']);
      state.showSpan(null);
      expect(c.read(shownTransactionPeriodProvider), isNull);
      expect(shown(c), hasLength(5));
    });

    test('searches everywhere, then comes back', () async {
      final c = await container();
      final state = c.read(transactionFilterStateProvider.notifier)
        ..move(-1)
        ..search('dec');
      expect(c.read(transactionFilterStateProvider).span, isNull);
      state.showMonth(BudgetMonth(2026, 12));
      expect(shown(c), ['dec1', 'dec2', 'decSorted']);
      // The month chosen again shows every date.
      state.showMonth(BudgetMonth(2026, 12));
      expect(c.read(transactionFilterStateProvider).span, isNull);
      state.search('dec1');
      expect(shown(c), ['dec1']);
      state.search(' ');
      expect(shown(c), ['nov1']);
    });

    test('searches a title everywhere', () async {
      final c = await container();
      c.read(transactionFilterStateProvider.notifier)
        ..showAccounts({'other'})
        ..choose(TransactionChoice.income)
        ..searchTitle('Avril');
      final filter = c.read(transactionFilterStateProvider);
      expect(filter.text, '"Avril"');
      expect(filter.accountIds, isEmpty);
      expect(filter.choice, TransactionChoice.all);
      expect(filter.span, isNull);
    });

    test('shows what there is to sort in the period, and a choice made twice '
        'is none', () async {
      final c = await container();
      final state = c.read(transactionFilterStateProvider.notifier)
        ..choose(TransactionChoice.toSort);
      expect(shown(c), ['dec1', 'dec2']);
      expect(c.read(shownToSortProvider).map((t) => t.id), ['dec1', 'dec2']);
      state.move(-1);
      expect(shown(c), ['nov1']);
      expect(c.read(shownToSortProvider).map((t) => t.id), ['nov1']);
      // A search looks everywhere, among what is to sort.
      state.search('dec');
      expect(shown(c), ['dec1', 'dec2']);
      state
        ..search('')
        ..choose(TransactionChoice.toSort);
      expect(shown(c), ['nov1']);
      state.choose(TransactionChoice.spending);
      expect(shown(c), ['nov1']);
    });

    test('starts afresh in another space', () async {
      final c = await container();
      c.read(transactionFilterStateProvider.notifier)
        ..showAccounts({'a1'})
        ..move(-1);
      spaces.add(const Space(id: 's2', kind: SpaceKind.shared, name: 'Home'));
      await pumpEventQueue();
      final filter = c.read(transactionFilterStateProvider);
      expect(filter.accountIds, isEmpty);
      expect(filter.offset, 0);
    });
  });
}
