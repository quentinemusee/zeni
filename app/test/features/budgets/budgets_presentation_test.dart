import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/presentation/budget_page.dart';
import 'package:zeni/features/budgets/presentation/project_page.dart';
import 'package:zeni/features/budgets/presentation/savings_goal_page.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/settings/presentation/settings_page.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

final now = DateTime(2026, 12, 10, 9);
final december = BudgetMonth(2026, 12);

const groceries = Category(
  id: 'c1',
  spaceId: 's1',
  nameKey: 'groceries',
  icon: 'shopping_cart',
);

final overview = BudgetOverview(
  spaceId: 's1',
  month: december,
  startsOn: DateTime(2026, 12),
  endsOn: DateTime(2026, 12, 31),
  summaries: const [
    MonthSummary(
      income: Money.eur(251000),
      spent: Money.eur(7000),
      saved: Money.eur(15000),
    ),
  ],
  budgets: const [
    BudgetProgress(
      budgetId: 'b1',
      categoryId: 'c1',
      amount: Money.eur(6000),
      carried: Money.eur(2000),
      available: Money.eur(8000),
      spent: Money.eur(3500),
      rollover: true,
    ),
    BudgetProgress(
      budgetId: 'b2',
      amount: Money.eur(5000),
      carried: Money.eur(0),
      available: Money.eur(5000),
      spent: Money.eur(7000),
      rollover: false,
    ),
  ],
  goals: [
    const SavingsGoalProgress(
      goalId: 'g1',
      kind: SavingsGoalKind.monthly,
      target: Money.eur(12000),
      saved: Money.eur(15000),
    ),
    SavingsGoalProgress(
      goalId: 'g2',
      kind: SavingsGoalKind.project,
      name: 'Trip',
      target: const Money.eur(300000),
      saved: const Money.eur(50000),
      dueOn: DateTime(2027, 5, 10),
      monthsLeft: 6,
      monthlyEffort: const Money.eur(41667),
    ),
  ],
);

void main() {
  late MockAuthRepository auth;
  late MockProfileRepository profile;
  late MockSpacesRepository spaces;
  late MockAccountsRepository accounts;
  late MockBudgetsRepository budgets;

  setUpAll(registerFallbacks);

  setUp(() {
    auth = MockAuthRepository();
    profile = MockProfileRepository();
    spaces = MockSpacesRepository();
    accounts = MockAccountsRepository();
    budgets = MockBudgetsRepository();
    when(() => auth.currentUserId).thenReturn('u1');
    when(auth.watchUserId).thenAnswer((_) => Stream.value('u1'));
    when(() => profile.watchProfile('u1')).thenAnswer(
      (_) => Stream.value(
        const UserProfile(
          id: 'u1',
          displayName: 'Léa Martin',
          language: AppLanguage.english,
        ),
      ),
    );
    when(() => profile.refresh(any())).thenAnswer((_) async => const Ok(null));
    when(spaces.refresh).thenAnswer((_) async => const Ok(null));
    when(spaces.watchSpaces).thenAnswer(
      (_) => Stream.value(const [Space(id: 's1', kind: SpaceKind.personal)]),
    );
    when(accounts.watchAccounts).thenAnswer(
      (_) => Stream.value([
        const Account(
          id: 'a2',
          spaceId: 's1',
          kind: AccountKind.savings,
          name: 'Livret A',
          balance: Money.eur(50000),
        ),
      ]),
    );
    when(() => budgets.watchOverview(any(), any())).thenAnswer((invocation) {
      final month = invocation.positionalArguments[1] as BudgetMonth;
      return Stream.value(month == december ? overview : null);
    });
    when(() => budgets.refresh(any(), any()))
        .thenAnswer((_) async => const Ok(null));
  });

  List<Override> overrides() {
    final transactions = emptyTransactionsRepository();
    when(transactions.watchCategories)
        .thenAnswer((_) => Stream.value(const [groceries]));
    return [
      authRepositoryProvider.overrideWithValue(auth),
      profileRepositoryProvider.overrideWithValue(profile),
      spacesRepositoryProvider.overrideWithValue(spaces),
      accountsRepositoryProvider.overrideWithValue(accounts),
      transactionsRepositoryProvider.overrideWithValue(transactions),
      budgetsRepositoryProvider.overrideWithValue(budgets),
      provisionsRepositoryProvider.overrideWithValue(
        emptyProvisionsRepository(),
      ),
      clockProvider.overrideWithValue(now),
    ];
  }

  Future<void> openRouter(WidgetTester tester, String location) async {
    final router = GoRouter(routes: $appRoutes, initialLocation: location);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...sharingOverrides(), ...overrides()],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('home screen', () {
    testWidgets('shows the month, its budgets and goals', (tester) async {
      await openRouter(tester, '/');

      expect(find.text('December 2026'), findsOneWidget);
      expect(find.text('Dec 1, 2026 – Dec 31, 2026'), findsOneWidget);
      expect(find.text('€70.00'), findsOneWidget);
      expect(find.text('€2,510.00'), findsOneWidget);
      expect(find.text('€150.00'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('€35.00 of €80.00'), findsOneWidget);
      expect(find.text('€45.00 left'), findsOneWidget);
      expect(find.text('Carried over: €20.00'), findsOneWidget);
      expect(find.text('All spending'), findsOneWidget);
      expect(find.text('€20.00 over'), findsOneWidget);
      expect(find.text('Monthly savings'), findsOneWidget);
      expect(find.text('Reached'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Trip'), 100);
      expect(find.text('By May 10, 2027'), findsOneWidget);
      expect(find.text('€416.67 per month to reach it'), findsOneWidget);
      verify(() => budgets.refresh('s1', december)).called(greaterThan(0));
    });

    testWidgets('moves between months', (tester) async {
      await openRouter(tester, '/');

      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();

      expect(find.text('November 2026'), findsOneWidget);
      verify(() => budgets.refresh('s1', BudgetMonth(2026, 11))).called(1);

      await tester.tap(find.text('November 2026'));
      await tester.pumpAndSettle();
      expect(find.text('December 2026'), findsOneWidget);

      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(find.text('January 2027'), findsOneWidget);
    });

    testWidgets('asks what to create first', (tester) async {
      await openRouter(tester, '/');

      await tester.scrollUntilVisible(find.text('Add a goal'), 100);
      await tester.drag(find.byType(ListView).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add a goal'));
      await tester.pumpAndSettle();

      expect(find.text('What do you want to do?'), findsOneWidget);
      expect(find.text('Save every month'), findsOneWidget);
      expect(find.text('Prepare a project'), findsOneWidget);

      await tester.tap(find.text('Limit a spending'));
      await tester.pumpAndSettle();
      expect(find.text('Choose what to limit'), findsOneWidget);
    });

    testWidgets('invites to create a first goal', (tester) async {
      when(() => budgets.watchOverview(any(), any())).thenAnswer(
        (_) => Stream.value(
          BudgetOverview(
            spaceId: 's1',
            month: december,
            startsOn: DateTime(2026, 12),
            endsOn: DateTime(2026, 12, 31),
          ),
        ),
      );
      await openRouter(tester, '/');

      expect(find.textContaining('No goal yet'), findsOneWidget);
    });
  });

  group('BudgetPage', () {
    testWidgets('creates a budget on a category', (tester) async {
      when(
        () => budgets.setBudget(
          spaceId: any(named: 'spaceId'),
          categoryId: any(named: 'categoryId'),
          amount: any(named: 'amount'),
          rollover: any(named: 'rollover'),
        ),
      ).thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const BudgetPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      verifyNever(
        () => budgets.setBudget(
          spaceId: any(named: 'spaceId'),
          categoryId: any(named: 'categoryId'),
          amount: any(named: 'amount'),
          rollover: any(named: 'rollover'),
        ),
      );

      await tester.tap(find.text('Choose what to limit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Groceries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter an amount greater than zero.'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), '400');
      await tester.tap(find.text('Carry over to next month'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      verify(
        () => budgets.setBudget(
          spaceId: 's1',
          categoryId: 'c1',
          amount: const Money.eur(40000),
          rollover: true,
        ),
      ).called(1);
      verify(() => budgets.refresh('s1', december)).called(1);
    });

    testWidgets('limits the whole month', (tester) async {
      when(
        () => budgets.setBudget(
          spaceId: any(named: 'spaceId'),
          categoryId: any(named: 'categoryId'),
          amount: any(named: 'amount'),
          rollover: any(named: 'rollover'),
        ),
      ).thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const BudgetPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Choose what to limit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All spending'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '1500');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      verify(
        () => budgets.setBudget(
          spaceId: 's1',
          categoryId: null,
          amount: const Money.eur(150000),
          rollover: false,
        ),
      ).called(1);
    });

    testWidgets('edits and stops a budget', (tester) async {
      when(() => budgets.deleteBudget('b1'))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(
        const BudgetPage(budgetId: 'b1'),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();

      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('60.00'), findsOneWidget);

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Stop this budget? Past months keep it.'), findsOne);
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      verify(() => budgets.deleteBudget('b1')).called(1);
    });
  });

  group('SavingsGoalPage', () {
    testWidgets('changes the monthly savings goal', (tester) async {
      when(() => budgets.setMonthlySavingsGoal('s1', const Money.eur(80000)))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const SavingsGoalPage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(find.text('120.00'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '800');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      verify(() => budgets.setMonthlySavingsGoal('s1', const Money.eur(80000)))
          .called(1);
    });

    testWidgets('deletes it', (tester) async {
      when(() => budgets.deleteSavingsGoal('g1'))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const SavingsGoalPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      verify(() => budgets.deleteSavingsGoal('g1')).called(1);
    });
  });

  group('ProjectPage', () {
    setUp(() {
      when(
        () => budgets.saveProject(
          spaceId: any(named: 'spaceId'),
          name: any(named: 'name'),
          target: any(named: 'target'),
          dueOn: any(named: 'dueOn'),
          accountId: any(named: 'accountId'),
          saved: any(named: 'saved'),
          projectId: any(named: 'projectId'),
        ),
      ).thenAnswer((_) async => const Ok(null));
    });

    testWidgets('creates a project with a date', (tester) async {
      await tester.pumpApp(const ProjectPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), 'Car');
      await tester.enterText(find.byType(TextFormField).at(1), '10000');
      await tester.enterText(find.byType(TextFormField).at(2), '1200');
      await tester.tap(find.text('Choose a date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      verify(
        () => budgets.saveProject(
          spaceId: 's1',
          name: 'Car',
          target: const Money.eur(1000000),
          dueOn: DateTime(2027, 12, 10),
          accountId: null,
          saved: const Money.eur(120000),
        ),
      ).called(1);
    });

    testWidgets('follows a savings account', (tester) async {
      await tester.pumpApp(
        const ProjectPage(projectId: 'g2'),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trip'), findsOneWidget);
      await tester.tap(find.text('None, I enter the amount'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Livret A').last);
      await tester.pumpAndSettle();
      expect(find.text('Amount put aside'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      verify(
        () => budgets.saveProject(
          projectId: 'g2',
          spaceId: 's1',
          name: 'Trip',
          target: const Money.eur(300000),
          dueOn: DateTime(2027, 5, 10),
          accountId: 'a2',
          saved: const Money.eur(0),
        ),
      ).called(1);
    });

    testWidgets('deletes a project', (tester) async {
      when(() => budgets.deleteSavingsGoal('g2'))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(
        const ProjectPage(projectId: 'g2'),
        overrides: overrides(),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Trip?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await tester.pumpAndSettle();

      verify(() => budgets.deleteSavingsGoal('g2')).called(1);
    });
  });

  group('budget month start', () {
    testWidgets('is chosen in the settings', (tester) async {
      when(() => budgets.setMonthStartDay('s1', 25))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const SettingsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(find.text('Day 1'), findsOneWidget);
      await tester.tap(find.text('Budget month starts on'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Day 25'),
        100,
        scrollable: find.descendant(
          of: find.byType(SimpleDialog),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('Day 25'));
      await tester.pumpAndSettle();

      verify(() => budgets.setMonthStartDay('s1', 25)).called(1);
      verify(spaces.refresh).called(1);
    });
  });
}
