import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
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

AccountTransaction tx(String id, String accountId, DateTime day) =>
    AccountTransaction(
      id: id,
      accountId: accountId,
      spaceId: 's1',
      bookedAt: day,
      amount: const Money.eur(-1000),
      rawLabel: 'LABEL $id',
      normalizedLabel: 'LABEL $id',
    );

void main() {
  final accounts = [
    account('a1', 'Checking', 'Bank One'),
    account('a2', 'Card', 'Bank One'),
    account('a3', 'Joint', 'Bank Two'),
  ];
  final transactions = [
    tx('dec1', 'a1', DateTime(2026, 12, 3)),
    tx('dec3', 'a3', DateTime(2026, 12, 5)),
    tx('nov1', 'a1', DateTime(2026, 11, 20)),
    tx('jul1', 'a2', DateTime(2026, 7, 2)),
  ];

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const TransactionsPage(),
      overrides: [
        transactionsRepositoryProvider.overrideWithValue(
          emptyTransactionsRepository(),
        ),
        transactionsProvider.overrideWith((ref) => Stream.value(transactions)),
        accountsProvider.overrideWith((ref) => Stream.value(accounts)),
        personalSpaceProvider.overrideWith(
          (ref) =>
              Stream.value(const Space(id: 's1', kind: SpaceKind.personal)),
        ),
        currentBudgetMonthProvider.overrideWithValue(BudgetMonth(2026, 12)),
      ],
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the current month, and moves by whole periods', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('LABEL dec1'), findsOneWidget);
    expect(find.text('LABEL nov1'), findsNothing);

    await tester.tap(find.byTooltip('Previous period'));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('LABEL nov1'), findsOneWidget);
    expect(find.text('LABEL dec1'), findsNothing);

    await tester.tap(find.byTooltip('Current period'));
    await tester.pumpAndSettle();
    expect(find.text('December 2026'), findsOneWidget);
  });

  testWidgets('changes the period length', (tester) async {
    await pump(tester);
    await tester.tap(find.text('December 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Half-year').last);
    await tester.pumpAndSettle();
    expect(find.text('July – December 2026'), findsOneWidget);
    expect(find.text('LABEL jul1'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous period'));
    await tester.pumpAndSettle();
    expect(find.text('January – June 2026'), findsOneWidget);

    await tester.tap(find.text('January – June 2026'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All dates').last);
    await tester.pumpAndSettle();
    expect(find.text('LABEL jul1'), findsOneWidget);
    expect(find.text('LABEL dec1'), findsOneWidget);
  });

  testWidgets('chooses accounts one by one or a whole bank', (tester) async {
    await pump(tester);
    await tester.tap(find.text('All accounts'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bank Two'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('2 accounts'), findsOneWidget);
    expect(find.text('LABEL dec3'), findsNothing);
    expect(find.text('LABEL dec1'), findsOneWidget);

    await tester.tap(find.text('2 accounts'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Card'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Checking'), findsOneWidget);

    await tester.tap(find.text('Checking'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All accounts').last);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('All accounts'), findsOneWidget);
    expect(find.text('LABEL dec3'), findsOneWidget);
  });
}
