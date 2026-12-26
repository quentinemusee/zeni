import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home/presentation/available_sheet.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/presentation/provision_page.dart';
import 'package:zeni/features/provisions/presentation/provisions_page.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

final _home = Provision(
  id: 'p1',
  name: 'Home insurance',
  amount: const Money.eur(120000),
  dueDates: const [DueDate(12, 15)],
  share: const Money.eur(10000),
  reserved: const Money.eur(110000),
  signature: 'ASSURANCE',
  upcoming: UpcomingOccurrence(
    dueOn: DateTime(2026, 12, 15),
    monthsLeft: 1,
    reserved: const Money.eur(110000),
  ),
  lastPaid: PaidOccurrence(
    dueOn: DateTime(2025, 12, 15),
    transactionId: 't1',
    paid: const Money.eur(125000),
    shortfall: const Money.eur(2000),
  ),
);

void main() {
  late MockProvisionsRepository provisions;

  setUpAll(registerFallbacks);

  setUp(() {
    provisions = emptyProvisionsRepository();
    when(() => provisions.watchProvisions(any()))
        .thenAnswer((_) => Stream.value([_home]));
    when(() => provisions.watchRecurring(any())).thenAnswer(
      (_) => Stream.value([
        RecurringSeries(
          signature: 'STREAMINGCO',
          accountId: 'a1',
          amount: const Money.eur(-1599),
          lastBookedOn: DateTime(2026, 11, 5),
          nextDueOn: DateTime(2026, 12, 5),
          expected: true,
        ),
      ]),
    );
    when(() => provisions.watchHeader(any())).thenAnswer(
      (_) => Stream.value(const [
        BalanceHeader(
          balance: Money.eur(500000),
          reserved: Money.eur(110000),
          plannedOut: Money.eur(1599),
          plannedIn: Money.eur(0),
          available: Money.eur(388401),
          monthEnd: Money.eur(498401),
        ),
      ]),
    );
    when(
      () => provisions.saveProvision(
        spaceId: any(named: 'spaceId'),
        name: any(named: 'name'),
        amount: any(named: 'amount'),
        categoryId: any(named: 'categoryId'),
        dueDates: any(named: 'dueDates'),
        sourceTransactionId: any(named: 'sourceTransactionId'),
        provisionId: any(named: 'provisionId'),
      ),
    ).thenAnswer((_) async => const Ok(null));
  });

  List<Override> overrides([MockTransactionsRepository? transactions]) => [
    provisionsRepositoryProvider.overrideWithValue(provisions),
    budgetsRepositoryProvider.overrideWithValue(emptyBudgetsRepository()),
    transactionsRepositoryProvider.overrideWithValue(
      transactions ?? emptyTransactionsRepository(),
    ),
    currentSpaceProvider.overrideWith(
      (ref) => Stream.value(const Space(id: 's1', kind: SpaceKind.personal)),
    ),
    currentBudgetMonthProvider.overrideWithValue(BudgetMonth(2026, 12)),
    clockProvider.overrideWithValue(DateTime(2026, 12, 10, 9)),
  ];

  testWidgets('tells where the available amount comes from', (tester) async {
    await tester.pumpApp(
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAvailable(context),
            child: const Text('open'),
          ),
        ),
      ),
      overrides: overrides(),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Where does this amount come from?'), findsOneWidget);
    expect(find.text('€5,000.00'), findsOneWidget);
    expect(find.text('-€1,100.00'), findsOneWidget);
    expect(find.text('-€15.99'), findsOneWidget);
    expect(find.text('€3,884.01'), findsOneWidget);
    expect(find.text('€4,984.01'), findsOneWidget);
  });

  testWidgets('lists provisions and recurring series', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpApp(const ProvisionsPage(), overrides: overrides());
    await tester.pumpAndSettle();

    expect(find.text('Home insurance'), findsOneWidget);
    expect(find.text('€1,100.00 of €1,200.00 reserved'), findsOneWidget);
    expect(find.text('€20.00 was missing when it was paid'), findsOneWidget);
    expect(find.text('€50.00 more than planned'), findsOneWidget);
    expect(find.text('Streamingco'), findsOneWidget);

    await tester.tap(find.text('Plan €1,250.00 from now on'));
    await tester.pumpAndSettle();
    verify(
      () => provisions.saveProvision(
        spaceId: 's1',
        name: 'Home insurance',
        amount: const Money.eur(125000),
        categoryId: null,
        dueDates: const [DueDate(12, 15)],
        provisionId: 'p1',
      ),
    ).called(1);
  });

  testWidgets('edits a provision', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ProvisionPage(provisionId: 'p1'),
      overrides: overrides(),
    );
    await tester.pumpAndSettle();

    expect(find.text('December 15'), findsOneWidget);
    expect(find.text('Every year'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(1), '1300');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    verify(
      () => provisions.saveProvision(
        spaceId: 's1',
        name: 'Home insurance',
        amount: const Money.eur(130000),
        categoryId: null,
        dueDates: const [DueDate(12, 15)],
        provisionId: 'p1',
      ),
    ).called(1);
  });

  testWidgets('creates a quarterly provision from a past payment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    final transactions = emptyTransactionsRepository();
    when(transactions.watchTransactions).thenAnswer(
      (_) => Stream.value([
        AccountTransaction(
          id: 't1',
          accountId: 'a1',
          spaceId: 's1',
          bookedAt: DateTime(2026, 11, 3),
          amount: const Money.eur(-4500),
          rawLabel: 'PRLV WATER COMPANY',
          normalizedLabel: 'WATER COMPANY',
        ),
        AccountTransaction(
          id: 't2',
          accountId: 'a1',
          spaceId: 's1',
          bookedAt: DateTime(2026, 11, 4),
          amount: const Money.eur(-1200),
          rawLabel: 'BAKERY',
          normalizedLabel: 'BAKERY',
        ),
      ]),
    );
    await tester.pumpApp(
      const ProvisionPage(),
      overrides: overrides(transactions),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Choose a past payment (optional)'));
    await tester.pumpAndSettle();
    expect(find.text('Bakery'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'water');
    await tester.pumpAndSettle();
    expect(find.text('Bakery'), findsNothing);
    await tester.tap(find.text('Water Company'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Every year'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Every quarter').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    verify(
      () => provisions.saveProvision(
        spaceId: 's1',
        name: 'Water Company',
        amount: const Money.eur(4500),
        categoryId: null,
        dueDates: const [
          DueDate(2, 3),
          DueDate(5, 3),
          DueDate(8, 3),
          DueDate(11, 3),
        ],
        sourceTransactionId: 't1',
      ),
    ).called(1);
  });
}
