import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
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

  Future<ProviderContainer> container({bool spaceKnown = true}) async {
    final container = ProviderContainer(
      overrides: [
        ...sharingOverrides(),
        transactionsProvider.overrideWith((ref) => Stream.value(transactions)),
        categoriesProvider.overrideWith((ref) => Stream.value(categories)),
        currentSpaceProvider.overrideWith(
          (ref) => spaceKnown
              ? Stream.value(const Space(id: 's1', kind: SpaceKind.personal))
              : const Stream.empty(),
        ),
        currentBudgetMonthProvider.overrideWithValue(BudgetMonth(2026, 12)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(uncategorizedCountProvider, (_, _) {});
    if (spaceKnown) {
      await container.read(currentSpaceProvider.future);
      await container.read(transactionsProvider.future);
      await container.read(categoriesProvider.future);
    }
    return container;
  }

  test('counts the current month by default', () async {
    final c = await container();
    expect(c.read(uncategorizedCountProvider), 2);
  });

  test('follows the period chosen on the transactions screen', () async {
    final c = await container();
    c.read(transactionPeriodOffsetProvider.notifier).move(-1);
    expect(c.read(uncategorizedCountProvider), 1);

    c.read(transactionPeriodSpanProvider.notifier).set(PeriodSpan.semester);
    expect(c.read(uncategorizedCountProvider), 4);

    c.read(transactionPeriodSpanProvider.notifier).set(null);
    expect(c.read(uncategorizedCountProvider), 4);
  });

  test('counts nothing until the period is known', () async {
    final c = await container(spaceKnown: false);
    expect(c.read(uncategorizedCountProvider), 0);
  });
}
