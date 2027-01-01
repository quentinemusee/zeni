import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home/presentation/upcoming.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/transactions_page.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

Account account(String id, String name, String bank) => Account(
  id: id,
  spaceId: 's1',
  connectionId: 'c-$bank',
  kind: AccountKind.checking,
  name: name,
  institutionName: bank,
  balance: const Money.eur(0),
);

AccountTransaction tx(
  String id,
  String accountId,
  DateTime day, {
  String category = 'food',
  int cents = -1000,
}) => AccountTransaction(
  id: id,
  accountId: accountId,
  spaceId: 's1',
  bookedAt: day,
  amount: Money.eur(cents),
  rawLabel: 'CB $id 1204',
  normalizedLabel: id,
  categoryId: category,
);

void main() {
  final accounts = [
    account('a1', 'Checking', 'Bank One'),
    account('a2', 'Card', 'Bank One'),
    account('a3', 'Joint', 'Bank Two'),
  ];
  final transactions = [
    tx('BAKERY', 'a1', DateTime(2026, 12, 3)),
    tx('CINEMA', 'a3', DateTime(2026, 12, 5), cents: -2000),
    tx('SALARY', 'a1', DateTime(2026, 11, 20), cents: 200000),
    tx('GARAGE', 'a2', DateTime(2026, 7, 2), category: 'unc'),
  ];
  const categories = [
    Category(
      id: 'unc',
      spaceId: 's1',
      nameKey: 'uncategorized',
      systemKind: CategorySystemKind.uncategorized,
    ),
    Category(id: 'food', spaceId: 's1', nameKey: 'food'),
  ];

  Future<void> pump(WidgetTester tester) async {
    final repository = MockAccountsRepository();
    when(repository.watchAccounts).thenAnswer((_) => Stream.value(accounts));
    when(repository.watchConnections).thenAnswer((_) => Stream.value(const []));
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const TransactionsPage(),
      overrides: [
        transactionsRepositoryProvider.overrideWithValue(
          emptyTransactionsRepository(),
        ),
        transactionsProvider.overrideWith((ref) => Stream.value(transactions)),
        categoriesProvider.overrideWith((ref) => Stream.value(categories)),
        accountsRepositoryProvider.overrideWithValue(repository),
        currentSpaceProvider.overrideWith(
          (ref) =>
              Stream.value(const Space(id: 's1', kind: SpaceKind.personal)),
        ),
        currentBudgetMonthProvider.overrideWithValue(BudgetMonth(2026, 12)),
        clockProvider.overrideWithValue(DateTime(2026, 12, 16)),
        upcomingItemsProvider.overrideWithValue(const []),
      ],
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('shows the current month, and moves by whole periods', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('December'), findsOneWidget);
    expect(find.text('Bakery'), findsOneWidget);
    expect(find.text('2 transactions'), findsOneWidget);
    expect(find.text('Salary'), findsNothing);

    await tap(tester, find.byTooltip('Previous period'));
    expect(find.text('November'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);

    await tap(tester, find.byTooltip('Next period'));
    expect(find.text('December'), findsOneWidget);
    // The next one has not started.
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('a bar shows its month', (tester) async {
    await pump(tester);
    await tap(tester, find.text('Jul'));
    expect(find.text('July'), findsOneWidget);
    expect(find.text('Garage'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);
  });

  testWidgets('changes the period length', (tester) async {
    await pump(tester);
    await tap(tester, find.text('December'));
    await tap(tester, find.text('Half-year').last);
    expect(find.text('July – December 2026'), findsOneWidget);
    expect(find.text('4 transactions'), findsOneWidget);
    await tap(tester, find.byTooltip('Previous period'));
    expect(find.text('January – June 2026'), findsOneWidget);
    expect(find.text('No transaction matches.'), findsOneWidget);

    await tap(tester, find.text('January – June 2026'));
    await tap(tester, find.text('All dates').last);
    expect(find.text('4 transactions'), findsOneWidget);
  });

  testWidgets('chooses accounts one by one or a whole bank', (tester) async {
    await pump(tester);
    Future<void> close() async {
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }

    await tap(tester, find.text('All accounts'));
    await tap(tester, find.text('Bank One'));
    await close();
    expect(find.text('2 accounts'), findsOneWidget);
    expect(find.text('Cinema'), findsNothing);
    expect(find.text('Bakery'), findsOneWidget);

    await tap(tester, find.text('2 accounts'));
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Card'));
    await close();
    expect(find.widgetWithText(FilterChip, 'Checking'), findsOneWidget);

    // Every account, one by one, is no choice any more.
    await tap(tester, find.widgetWithText(FilterChip, 'Checking'));
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Card'));
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Joint'));
    await close();
    expect(find.text('All accounts'), findsOneWidget);
    expect(find.text('Cinema'), findsOneWidget);
  });

  testWidgets('one tap shows a single account, another one all of them', (
    tester,
  ) async {
    await pump(tester);
    await tap(tester, find.text('All accounts'));
    await tap(tester, find.widgetWithText(CheckboxListTile, 'Joint'));
    expect(find.widgetWithText(FilterChip, 'Joint'), findsOneWidget);
    expect(find.text('Cinema'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);

    await tap(tester, find.widgetWithText(CheckboxListTile, 'All accounts'));
    expect(find.text('Bakery'), findsOneWidget);
  });

  testWidgets('searches every date, then comes back to the month', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(find.byType(TextField), 'garage');
    await tester.pumpAndSettle();
    expect(find.text('All dates'), findsOneWidget);
    expect(find.text('Garage'), findsOneWidget);
    expect(find.text('1 transaction'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'more than 15');
    await tester.pumpAndSettle();
    expect(find.text('Cinema'), findsOneWidget);
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Bakery'), findsNothing);
    // Removing the chip removes it from the search.
    await tap(tester, find.byIcon(Icons.clear).first);
    expect(find.text('December'), findsOneWidget);
    expect(find.text('Bakery'), findsOneWidget);
  });

  testWidgets('narrows to what is to sort, spent or earned', (tester) async {
    await pump(tester);
    await tap(tester, find.text('Income'));
    expect(find.text('No transaction matches.'), findsOneWidget);
    await tap(tester, find.byTooltip('Previous period'));
    expect(find.text('Salary'), findsOneWidget);

    // What is to sort is that of the period shown: nothing in November.
    expect(find.textContaining('To sort'), findsNothing);
    await tap(tester, find.text('Income'));
    for (var i = 0; i < 4; i++) {
      await tap(tester, find.byTooltip('Previous period'));
    }
    expect(find.text('July'), findsOneWidget);
    await tap(tester, find.text('To sort (1)'));
    expect(find.text('Quick sort'), findsOneWidget);
    expect(find.text('Garage'), findsOneWidget);
    await tap(tester, find.text('To sort (1)'));
    expect(find.text('July'), findsOneWidget);
  });
}
