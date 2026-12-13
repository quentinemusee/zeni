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
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/presentation/balance_header_card.dart';
import 'package:zeni/features/provisions/presentation/provision_page.dart';
import 'package:zeni/features/provisions/presentation/provisions_page.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

final _home = Provision(
  id: 'p1',
  name: 'Home insurance',
  amount: const Money.eur(120000),
  dueDates: const [DueDate(12, 15)],
  share: const Money.eur(10000),
  reserved: const Money.eur(110000),
  matchPattern: 'ASSURANCE',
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
        matchPattern: any(named: 'matchPattern'),
        tolerancePercent: any(named: 'tolerancePercent'),
        provisionId: any(named: 'provisionId'),
      ),
    ).thenAnswer((_) async => const Ok(null));
  });

  List<Override> overrides() => [
    provisionsRepositoryProvider.overrideWithValue(provisions),
    budgetsRepositoryProvider.overrideWithValue(emptyBudgetsRepository()),
    transactionsRepositoryProvider.overrideWithValue(
      emptyTransactionsRepository(),
    ),
    personalSpaceProvider.overrideWith(
      (ref) => Stream.value(const Space(id: 's1', kind: SpaceKind.personal)),
    ),
    currentBudgetMonthProvider.overrideWithValue(BudgetMonth(2026, 12)),
    clockProvider.overrideWithValue(DateTime(2026, 12, 10, 9)),
  ];

  testWidgets('the header shows what is available', (tester) async {
    await tester.pumpApp(
      const Scaffold(body: BalanceHeaderCard()),
      overrides: overrides(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('€3,884.01'), findsOneWidget);
    expect(find.text('-€1,100.00'), findsOneWidget);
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
    expect(find.text('STREAMINGCO'), findsOneWidget);

    await tester.tap(find.text('Plan €1,250.00 from now on'));
    await tester.pumpAndSettle();
    verify(
      () => provisions.saveProvision(
        spaceId: 's1',
        name: 'Home insurance',
        amount: const Money.eur(125000),
        categoryId: null,
        dueDates: const [DueDate(12, 15)],
        matchPattern: 'ASSURANCE',
        tolerancePercent: 10,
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
        matchPattern: 'ASSURANCE',
        tolerancePercent: 10,
        provisionId: 'p1',
      ),
    ).called(1);
  });

  testWidgets('needs due dates in different months', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpApp(const ProvisionPage(), overrides: overrides());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'Tax');
    await tester.enterText(find.byType(TextFormField).at(1), '300');
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Add a due date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    }
    expect(find.text('One due date per month at most'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    verify(
      () => provisions.saveProvision(
        spaceId: 's1',
        name: 'Tax',
        amount: const Money.eur(30000),
        categoryId: null,
        dueDates: const [DueDate(12, 10)],
        matchPattern: null,
        tolerancePercent: 10,
      ),
    ).called(1);
  });
}
