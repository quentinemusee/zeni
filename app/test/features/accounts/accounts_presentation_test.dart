import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/bank_sync_outcome.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';
import 'package:zeni/features/accounts/presentation/accounts_page.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/consent_page.dart';
import 'package:zeni/features/accounts/presentation/institutions_page.dart';
import 'package:zeni/features/accounts/presentation/manual_account_page.dart';
import 'package:zeni/features/accounts/presentation/net_worth_page.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

final now = DateTime(2026, 12, 12, 10);

final checking = Account(
  id: 'a1',
  spaceId: 's1',
  connectionId: 'c1',
  kind: AccountKind.checking,
  name: 'Compte de dépôt',
  institutionName: 'BNP Paribas',
  balance: const Money.eur(150000),
  balanceAt: now,
  expectedBalance: const Money.eur(140000),
);

// A payment card the bank exposes as an account: never listed.
const card = Account(
  id: 'k1',
  spaceId: 's1',
  connectionId: 'c1',
  kind: AccountKind.checking,
  name: 'Visa Premier',
  balance: Money.eur(-4200),
  isCard: true,
);

final livret = Account(
  id: 'a2',
  spaceId: 's1',
  kind: AccountKind.savings,
  name: 'Livret A',
  balance: const Money.eur(800000),
  balanceAt: now,
);

void main() {
  late MockAccountsRepository accounts;
  late MockBankLinkRepository bankLink;
  late MockSpacesRepository spaces;

  setUpAll(registerFallbacks);

  setUp(() {
    accounts = MockAccountsRepository();
    bankLink = MockBankLinkRepository();
    spaces = MockSpacesRepository();
    when(accounts.refresh).thenAnswer((_) async => const Ok(null));
    when(accounts.watchAccounts)
        .thenAnswer((_) => Stream.value([checking, livret, card]));
    when(accounts.watchConnections).thenAnswer(
      (_) => Stream.value([
        BankConnection(
          id: 'c1',
          institutionName: 'BNP Paribas',
          institutionCountry: 'FR',
          consentExpiresAt: now.add(const Duration(days: 3)),
          status: BankConnectionStatus.active,
        ),
      ]),
    );
    when(() => accounts.watchNetWorth(any())).thenAnswer(
      (_) => Stream.value(
        const NetWorth([
          NetWorthLine(
            kind: AccountKind.checking,
            balance: Money.eur(150000),
            accountCount: 1,
            expectedBalance: Money.eur(140000),
          ),
          NetWorthLine(
            kind: AccountKind.savings,
            balance: Money.eur(800000),
            accountCount: 1,
          ),
        ]),
      ),
    );
    when(spaces.watchSpaces).thenAnswer(
      (_) => Stream.value(const [Space(id: 's1', kind: SpaceKind.personal)]),
    );
  });

  List<Override> overrides() => [
    accountsRepositoryProvider.overrideWithValue(accounts),
    bankLinkRepositoryProvider.overrideWithValue(bankLink),
    spacesRepositoryProvider.overrideWithValue(spaces),
    clockProvider.overrideWithValue(now),
    transactionsRepositoryProvider.overrideWithValue(
      emptyTransactionsRepository(),
    ),
    budgetsRepositoryProvider.overrideWithValue(emptyBudgetsRepository()),
    provisionsRepositoryProvider.overrideWithValue(emptyProvisionsRepository()),
  ];

  group('AccountsPage', () {
    testWidgets('groups accounts and offers to reconnect', (tester) async {
      await tester.pumpApp(const AccountsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(find.text('Current accounts'), findsOneWidget);
      expect(find.text('Savings'), findsOneWidget);
      expect(find.text('Compte de dépôt'), findsOneWidget);
      expect(find.text('Livret A'), findsOneWidget);
      expect(find.text('Visa Premier'), findsNothing);
      expect(
        find.text('BNP Paribas: the link expires in 3 days'),
        findsOneWidget,
      );
      expect(find.text('Reconnect'), findsOneWidget);
      expect(find.textContaining('Link valid until'), findsOneWidget);
      expect(find.textContaining('Updated'), findsOneWidget);
      // Account and group header both show the expected balance large,
      // and the booked one next to it.
      expect(find.text('€1,400.00'), findsNWidgets(2));
      expect(find.text('Booked: €1,500.00'), findsNWidgets(2));
      verify(accounts.refresh).called(1);
    });

    testWidgets('pulls to sync the banks and shows limits', (tester) async {
      when(bankLink.sync)
          .thenAnswer((_) async => const Ok([BankSyncOutcome.rateLimited]));
      await tester.pumpApp(const AccountsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.fling(find.text('Livret A'), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();

      verify(bankLink.sync).called(1);
      expect(find.textContaining('a few syncs a day'), findsOneWidget);
    });

    testWidgets('changes the kind of an account', (tester) async {
      when(() => accounts.setAccountKind('a2', AccountKind.investment))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const AccountsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Livret A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change type'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Investment'));
      await tester.pumpAndSettle();

      verify(() => accounts.setAccountKind('a2', AccountKind.investment))
          .called(1);
    });

    testWidgets('deletes a manual account after confirmation', (tester) async {
      when(() => accounts.deleteManualAccount('a2'))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const AccountsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Livret A'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Livret A?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      verify(() => accounts.deleteManualAccount('a2')).called(1);
    });

    testWidgets('removes a bank after confirmation', (tester) async {
      when(() => bankLink.unlink('c1'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      await tester.pumpApp(const AccountsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Compte de dépôt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove this bank'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove this bank'));
      await tester.pumpAndSettle();

      verify(() => bankLink.unlink('c1')).called(1);
      expect(find.textContaining('No connection'), findsOneWidget);
    });

    testWidgets('shows the empty state and the add options', (tester) async {
      when(accounts.watchAccounts).thenAnswer((_) => Stream.value(const []));
      when(accounts.watchConnections).thenAnswer((_) => Stream.value(const []));
      await tester.pumpApp(const AccountsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(find.textContaining('No account yet'), findsOneWidget);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('Link a bank'), findsOneWidget);
      expect(find.text('Manual account'), findsOneWidget);
    });
  });

  group('InstitutionsPage', () {
    testWidgets('filters banks and starts a consent', (tester) async {
      when(() => bankLink.listInstitutions('FR')).thenAnswer(
        (_) async => const Ok([
          Institution(name: 'BNP Paribas', country: 'FR'),
          Institution(name: 'Crédit Agricole', country: 'FR'),
        ]),
      );
      when(
        () =>
            bankLink.startLink(any(), connectionId: any(named: 'connectionId')),
      ).thenAnswer((_) async => const Err(BankNotConfiguredFailure()));
      await tester.pumpApp(const InstitutionsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'credit');
      await tester.pumpAndSettle();
      expect(find.text('BNP Paribas'), findsNothing);
      await tester.tap(find.text('Crédit Agricole'));
      await tester.pumpAndSettle();
      expect(find.text('Where to approve the access?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      verifyNever(
        () =>
            bankLink.startLink(any(), connectionId: any(named: 'connectionId')),
      );
      await tester.tap(find.text('Crédit Agricole'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browser'));
      await tester.pumpAndSettle();

      verify(
        () => bankLink.startLink(
          const Institution(name: 'Crédit Agricole', country: 'FR'),
        ),
      ).called(1);
      expect(find.textContaining("isn't set up"), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No bank found'), findsOneWidget);
    });

    testWidgets('offers to retry when the list fails', (tester) async {
      when(() => bankLink.listInstitutions('FR'))
          .thenAnswer((_) async => const Err(BankUnavailableFailure()));
      await tester.pumpApp(const InstitutionsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(find.textContaining("isn't responding"), findsOneWidget);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      verify(() => bankLink.listInstitutions('FR')).called(2);
    });
  });

  group('ConsentHandoffView', () {
    testWidgets('waits for the bank in the browser', (tester) async {
      await tester.pumpApp(
        ConsentHandoffView(opening: const LinkOpened(), onOpenSettings: (_) {}),
      );
      expect(find.text('Continue with your bank'), findsOneWidget);
      expect(find.text('Open its settings'), findsNothing);
    });

    testWidgets('offers the settings of the app claiming the page', (
      tester,
    ) async {
      const app = LinkApp(package: 'com.example.bank', label: 'Example Bank');
      LinkApp? opened;
      await tester.pumpApp(
        ConsentHandoffView(
          opening: const LinkOpenedInBrowser(app),
          onOpenSettings: (app) => opened = app,
        ),
      );
      expect(
        find.textContaining('The Example Bank app claims'),
        findsOneWidget,
      );
      await tester.tap(find.text('Open its settings'));
      expect(opened, app);
    });

    testWidgets('offers the browser when the bank app may fail', (
      tester,
    ) async {
      var retried = false;
      await tester.pumpApp(
        ConsentHandoffView(
          opening: const LinkOpened(),
          onOpenSettings: (_) {},
          onOpenInBrowser: () => retried = true,
        ),
      );
      await tester.tap(find.text('Open in the browser'));
      expect(retried, isTrue);
    });

    testWidgets('says when nothing can open the page', (tester) async {
      await tester.pumpApp(
        ConsentHandoffView(
          opening: const LinkNotOpened(),
          onOpenSettings: (_) {},
        ),
      );
      expect(find.textContaining('No app on this phone'), findsOneWidget);
    });
  });

  group('ManualAccountPage', () {
    testWidgets('validates then creates an account', (tester) async {
      when(
        () => accounts.createManualAccount(
          spaceId: any(named: 'spaceId'),
          name: any(named: 'name'),
          kind: any(named: 'kind'),
          balance: any(named: 'balance'),
          institutionName: any(named: 'institutionName'),
        ),
      ).thenAnswer((_) async => const Ok('a3'));
      await tester.pumpApp(const ManualAccountPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsOneWidget);
      expect(find.textContaining('Enter an amount'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'PEA');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Balance'),
        '12 000,50',
      );
      await tester.tap(find.text('Investment'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      verify(
        () => accounts.createManualAccount(
          spaceId: 's1',
          name: 'PEA',
          kind: AccountKind.investment,
          balance: const Money.eur(1200050),
          institutionName: '',
        ),
      ).called(1);
    });

    testWidgets('edits an existing account', (tester) async {
      when(
        () => accounts.updateManualAccount(
          accountId: any(named: 'accountId'),
          name: any(named: 'name'),
          kind: any(named: 'kind'),
          balance: any(named: 'balance'),
          institutionName: any(named: 'institutionName'),
        ),
      ).thenAnswer((_) async => const Err(UnauthorizedFailure()));
      await tester.pumpApp(
        const ManualAccountPage(accountId: 'a2'),
        overrides: overrides(),
        locale: const Locale('fr'),
      );
      await tester.pumpAndSettle();

      expect(find.text('Modifier le compte'), findsOneWidget);
      expect(find.text('8000,00'), findsOneWidget);
      await tester.tap(find.text('Enregistrer'));
      await tester.pumpAndSettle();

      verify(
        () => accounts.updateManualAccount(
          accountId: 'a2',
          name: 'Livret A',
          kind: AccountKind.savings,
          balance: const Money.eur(800000),
          institutionName: '',
        ),
      ).called(1);
      expect(find.textContaining('session'), findsOneWidget);
    });
  });

  testWidgets('NetWorthPage shows the totals by kind', (tester) async {
    await tester.pumpApp(const NetWorthPage(), overrides: overrides());
    await tester.pumpAndSettle();

    expect(find.text('Total'), findsOneWidget);
    expect(find.text(r'$9,400.00'), findsNothing);
    // The total counts the expected balance; the booked one is beside it.
    expect(find.text('€9,400.00'), findsOneWidget);
    expect(find.text('Booked: €9,500.00'), findsOneWidget);
    expect(find.text('Investments'), findsOneWidget);
    expect(find.text('€0.00'), findsOneWidget);
    expect(find.textContaining('never count'), findsOneWidget);
  });

  testWidgets('NetWorthPage without accounts', (tester) async {
    when(() => accounts.watchNetWorth(any()))
        .thenAnswer((_) => Stream.value(const NetWorth([])));
    await tester.pumpApp(const NetWorthPage(), overrides: overrides());
    await tester.pumpAndSettle();
    expect(find.textContaining('will appear'), findsOneWidget);
  });

  group('bank return link', () {
    Future<void> open(WidgetTester tester, String location) async {
      final auth = MockAuthRepository();
      final profile = MockProfileRepository();
      when(() => auth.currentUserId).thenReturn('u1');
      when(auth.watchUserId).thenAnswer((_) => Stream.value('u1'));
      when(() => profile.watchProfile('u1'))
          .thenAnswer((_) => Stream.value(null));
      when(() => profile.refresh(any()))
          .thenAnswer((_) async => const Ok(null));
      when(spaces.refresh).thenAnswer((_) async => const Ok(null));
      final router = GoRouter(routes: $appRoutes, initialLocation: location);
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...sharingOverrides(),
            ...overrides(),
            authRepositoryProvider.overrideWithValue(auth),
            profileRepositoryProvider.overrideWithValue(profile),
          ],
          child: MaterialApp.router(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
    }

    testWidgets('completes the consent and opens the accounts', (tester) async {
      final completer = Completer<Result<void, Failure>>();
      when(() => bankLink.completeLink(code: 'the-code', state: 'the-state'))
          .thenAnswer((_) => completer.future);
      await open(tester, '/dev/bank/return?code=the-code&state=the-state');
      await tester.pump();
      await tester.pump();
      expect(find.text('Linking your accounts…'), findsOneWidget);

      completer.complete(const Ok(null));
      await tester.pumpAndSettle();
      expect(find.text('Bank linked'), findsOneWidget);
      expect(find.text('Accounts'), findsOneWidget);
    });

    testWidgets('shows a refused consent', (tester) async {
      await open(tester, '/bank/return?error=access_denied&state=s');
      await tester.pumpAndSettle();
      expect(find.textContaining("didn't go through"), findsOneWidget);

      await tester.tap(find.text('Back to accounts'));
      await tester.pumpAndSettle();
      expect(find.text('Accounts'), findsOneWidget);
    });
  });
}
