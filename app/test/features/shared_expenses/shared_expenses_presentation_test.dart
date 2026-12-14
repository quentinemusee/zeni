import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/shared_expenses/presentation/balance_page.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/request_text.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _personal = Space(id: 'p', kind: SpaceKind.personal);
const _home = Space(id: 'h', kind: SpaceKind.shared, name: 'Home');
const _account = Account(
  id: 'a1',
  spaceId: 'p',
  connectionId: 'c1',
  kind: AccountKind.checking,
  name: 'Main',
  balance: Money.eur(0),
);

AccountTransaction _tx({String? sharedSpaceId, String? paidBy}) =>
    AccountTransaction(
      id: 't1',
      accountId: paidBy == 'u2' ? 'hidden' : 'a1',
      spaceId: paidBy == 'u2' ? 'h' : 'p',
      bookedAt: DateTime(2026, 12, 5),
      amount: const Money.eur(-9000),
      rawLabel: 'COURSES',
      normalizedLabel: 'COURSES',
      sharedSpaceId: sharedSpaceId,
      paidBy: paidBy,
    );

void main() {
  late MockSharingRepository sharing;
  late MockSharedExpensesRepository expenses;
  late MockSpacesRepository spaces;
  late MockAccountsRepository accounts;
  late MockTransactionsRepository transactions;

  setUpAll(() {
    registerFallbacks();
    registerFallbackValue((
      spaceId: '',
      fromUser: '',
      toUser: '',
      amount: const Money.eur(0),
    ));
  });

  setUp(() {
    sharing = emptySharingRepository();
    when(() => sharing.watchMembers('h')).thenAnswer(
      (_) => Stream.value([
        SpaceMember(
          userId: 'u1',
          displayName: 'Léa',
          isOwner: true,
          trustAll: false,
          joinedAt: DateTime(2026),
        ),
        SpaceMember(
          userId: 'u2',
          displayName: 'Sam',
          isOwner: false,
          trustAll: false,
          joinedAt: DateTime(2026, 2),
        ),
      ]),
    );
    expenses = emptySharedExpensesRepository();
    spaces = MockSpacesRepository();
    when(spaces.refresh).thenAnswer((_) async => const Ok(null));
    when(spaces.watchSpaces)
        .thenAnswer((_) => Stream.value(const [_personal, _home]));
    accounts = MockAccountsRepository();
    when(accounts.refresh).thenAnswer((_) async => const Ok(null));
    when(accounts.watchAccounts)
        .thenAnswer((_) => Stream.value(const [_account]));
    transactions = emptyTransactionsRepository();
    when(() => transactions.watchSplits(any()))
        .thenAnswer((_) => Stream.value(const []));
  });

  List<Override> overrides(Space current, List<AccountTransaction> list) => [
    spacesRepositoryProvider.overrideWithValue(spaces),
    accountsRepositoryProvider.overrideWithValue(accounts),
    transactionsRepositoryProvider.overrideWithValue(transactions),
    budgetsRepositoryProvider.overrideWithValue(emptyBudgetsRepository()),
    provisionsRepositoryProvider.overrideWithValue(emptyProvisionsRepository()),
    currentSpaceProvider.overrideWith((ref) => Stream.value(current)),
    authUserIdProvider.overrideWith((ref) => Stream.value('u1')),
    transactionsProvider.overrideWith((ref) => Stream.value(list)),
  ];

  Future<void> pumpSheet(
    WidgetTester tester,
    Space current,
    AccountTransaction transaction,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const Scaffold(body: TransactionSheet(transactionId: 't1')),
      overrides: overrides(current, [transaction]),
      sharing: sharing,
      sharedExpenses: expenses,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the holder shares an expense with the group', (tester) async {
    when(
      () => expenses.share(
        transactionId: 't1',
        spaceId: 'h',
        amount: any(named: 'amount'),
        shares: any(named: 'shares'),
      ),
    ).thenAnswer((_) async => const Ok(null));
    await pumpSheet(tester, _personal, _tx());

    await tester.tap(find.text('Shared expense'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('visible to the members of Home'),
      findsOneWidget,
    );
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    verify(() => expenses.share(transactionId: 't1', spaceId: 'h')).called(1);
    expect(find.text('Expense shared'), findsOneWidget);
  });

  testWidgets('a card transaction shows its card and can be shared', (
    tester,
  ) async {
    when(accounts.watchAccounts).thenAnswer(
      (_) => Stream.value(const [
        _account,
        Account(
          id: 'k1',
          spaceId: 'p',
          connectionId: 'c1',
          kind: AccountKind.checking,
          name: 'Visa',
          balance: Money.eur(0),
          isCard: true,
        ),
      ]),
    );
    final transaction = _tx();
    await pumpSheet(
      tester,
      _personal,
      AccountTransaction(
        id: transaction.id,
        accountId: 'k1',
        spaceId: transaction.spaceId,
        bookedAt: transaction.bookedAt,
        amount: transaction.amount,
        rawLabel: transaction.rawLabel,
        normalizedLabel: transaction.normalizedLabel,
      ),
    );

    expect(find.text('Visa'), findsOneWidget);
    expect(find.text('Shared expense'), findsOneWidget);
  });

  testWidgets('free amounts must add up to the shared amount', (tester) async {
    await pumpSheet(tester, _personal, _tx());
    await tester.tap(find.text('Shared expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Amounts per member'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Léa (you)'),
      '50',
    );
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    expect(find.textContaining('The parts must add up to'), findsOneWidget);
    verifyNever(
      () => expenses.share(
        transactionId: any(named: 'transactionId'),
        spaceId: any(named: 'spaceId'),
        amount: any(named: 'amount'),
        shares: any(named: 'shares'),
      ),
    );
  });

  testWidgets('a member sees what another paid, not their account', (
    tester,
  ) async {
    when(expenses.watchExpenses).thenAnswer(
      (_) => Stream.value([
        (
          transactionId: 't1',
          spaceId: 'h',
          amount: const Money.eur(-9000),
          payerId: 'u2',
          balanced: true,
          shares: const [
            (userId: 'u1', amount: Money.eur(-4500)),
            (userId: 'u2', amount: Money.eur(-4500)),
          ],
        ),
      ]),
    );
    await pumpSheet(tester, _home, _tx(sharedSpaceId: 'h', paidBy: 'u2'));

    expect(find.text('Shared with Home'), findsOneWidget);
    expect(find.textContaining('Paid by Sam'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Account'), findsNothing);
    expect(find.text('Split'), findsNothing);
    expect(find.text('Stop sharing'), findsNothing);
    expect(find.text('Shared expense'), findsNothing);
  });

  testWidgets('the balance settles what a member owes', (tester) async {
    when(() => expenses.watchPlan('h')).thenAnswer(
      (_) => Stream.value([
        (
          spaceId: 'h',
          fromUser: 'u2',
          toUser: 'u1',
          amount: const Money.eur(4500),
        ),
      ]),
    );
    when(() => expenses.recordSettlement(any()))
        .thenAnswer((_) async => const Ok(null));
    tester.view.physicalSize = const Size(1080, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const BalancePage(),
      overrides: overrides(_home, [_tx(sharedSpaceId: 'h', paidBy: 'u1')]),
      sharing: sharing,
      sharedExpenses: expenses,
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Sam owes'), findsOneWidget);
    expect(find.text('COURSES'), findsOneWidget);
    await tester.tap(find.text('Settle'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settle').last);
    await tester.pumpAndSettle();
    verify(
      () => expenses.recordSettlement((
        spaceId: 'h',
        fromUser: 'u2',
        toUser: 'u1',
        amount: const Money.eur(4500),
      )),
    ).called(1);
  });

  test('a default split request names each part', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    SpaceRequest request(Object? split) => SpaceRequest(
      id: 'r1',
      spaceId: 'h',
      kind: SpaceRequestKind.expenseSplit,
      payload: {'split': split},
      status: SpaceRequestStatus.pending,
      createdAt: DateTime(2026, 12, 14),
    );
    expect(
      requestText(
        l10n,
        request(const {'u1': 70, 'u2': 30}),
        const {},
        names: const {'u1': 'Léa'},
      ),
      'Default split: Léa: 70%, A former member: 30%',
    );
    expect(
      requestText(l10n, request(null), const {}),
      'Default split: Equal parts',
    );
  });
}
