import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/accounts/presentation/consent_page.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// The accounts, their operations and the banks behind them.
void main() {
  setUpAll(loadPhoneFonts);

  testWidgets('an account opens its own operations', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Compte en ligne');
    await zeni.see('€412.18');
    // Only what happened on this account, the newest first.
    final shown = tester
        .widgetList<TransactionTile>(find.byType(TransactionTile))
        .map((tile) => tile.transaction);
    expect(shown, isNotEmpty);
    expect(shown.map((t) => t.accountId).toSet(), {DemoHousehold.online});

    await zeni.tap('Helloasso');
    await zeni.see('Label from the bank');
    await zeni.see('PRLV SEPA HELLOASSO');
    await zeni.back();

    // The other accounts are one tap away.
    await zeni.tap('Livret A');
    await zeni.see('€8,250.00');
    // Back returns to where the user was.
    await zeni.back();
    await zeni.see('Hello Camille');
  });

  testWidgets('the operations of every account come together', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tap('All transactions');
    await zeni.see('All accounts');
    Set<String> accounts() => {
      for (final tile in tester.widgetList<TransactionTile>(
        find.byType(TransactionTile),
      ))
        tile.transaction.accountId,
    };
    expect(accounts(), {DemoHousehold.checking, DemoHousehold.online});

    // One of them can be singled out.
    await zeni.tap('All accounts');
    await zeni.tap('Compte en ligne');
    await zeni.back();
    expect(accounts(), {DemoHousehold.online});
    // The card brings every account back.
    await zeni.openTab('Accounts');
    await zeni.tap('All transactions');
    await zeni.see('All accounts');
  });

  testWidgets('a payment card is never an account', (tester) async {
    final server = FakeSupabase();
    // The bank lists one, and gives operations for it.
    for (final row in server.data.transactions) {
      if (row['raw_label'] == 'PRLV SEPA HELLOASSO') {
        row['account_id'] = DemoHousehold.card;
      }
    }
    final zeni = await ZeniTester.start(tester, server: server);

    zeni.dontSee('Carte Visa');
    await zeni.openTab('Accounts');
    zeni.dontSee('Carte Visa');
    await zeni.see(RegExp('^3 accounts'));
    await zeni.tap('All transactions');
    await zeni.tap('All accounts');
    await zeni.see('Compte en ligne');
    zeni.dontSee('Carte Visa');
    await zeni.back();

    // Its operations stay, under the name of the bank.
    await zeni.tap('Helloasso');
    await zeni.see('Banque des Alpes');
    zeni.dontSee('Carte Visa');
  });

  testWidgets('income and spending of an account can be told apart', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Compte courant');
    await zeni.tap('Income');
    final shown = tester.widgetList<TransactionTile>(
      find.byType(TransactionTile),
    );
    expect(shown, isNotEmpty);
    expect(shown.every((t) => !t.transaction.amount.isNegative), isTrue);
  });

  testWidgets('a manual account is created, updated, then deleted', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tapIcon('Add');
    await zeni.tap('Manual account');
    await zeni.type('Name', 'Tirelire');
    await zeni.type('Balance', '120.50');
    await zeni.tap('Save');
    await zeni.see('Tirelire');
    await zeni.see('€120.50');

    await zeni.tap('Tirelire');
    await zeni.tap('Update the balance');
    await zeni.type('Balance', '95');
    await zeni.tap('Save');
    await zeni.see('€95.00');

    await zeni.tapIcon('Account options');
    await zeni.tap('Delete');
    await zeni.see('Delete Tirelire?');
    await zeni.tap('Delete');
    // The page of what is gone closes.
    await zeni.see('Net worth');
    zeni.dontSee('Tirelire');
    expect(
      zeni.server.data.accounts.where((row) => row['name'] == 'Tirelire'),
      isEmpty,
    );
  });

  testWidgets('another kind moves an account to its group', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tap('Compte en ligne');
    await zeni.tapIcon('Account options');
    await zeni.tap('Change type');
    await zeni.tap('Savings account');
    final row = zeni.server.data.accounts.firstWhere(
      (row) => row['id'] == DemoHousehold.online,
    );
    expect(row['kind'], 'savings');
  });

  testWidgets('the link with a bank is renewed before it ends', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.see(RegExp('Néo Banque: the link expires in 5 days'));
    await zeni.tap('Reconnect');
    await zeni.tap('Browser');
    expect(zeni.links.opened.single.inBrowser, isTrue);

    await zeni.openLink('/dev/bank/return?code=code-1&state=state-1');
    await zeni.see('Net worth');
    zeni.dontSee(RegExp('the link expires'));
  });

  testWidgets('a link of another app never chooses the page of the bank', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openLink(
      '/accounts/consent?url=https%3A%2F%2Fbank.example%2Fsign-in',
    );
    await zeni.see('Net worth');
    expect(find.byType(ConsentPage), findsNothing);
  });

  testWidgets('a consent refused at the bank links nothing', (tester) async {
    final zeni = await ZeniTester.start(tester);
    final before = zeni.server.data.connections.length;
    await zeni.openLink('/dev/bank/return?error=access_denied&state=state-1');
    await zeni.see(
      "Linking with the bank didn't go through. Please try again.",
    );
    await zeni.tap('Back to accounts');
    await zeni.see('Net worth');
    expect(zeni.server.data.connections, hasLength(before));
  });

  testWidgets('a consent the server refuses says so', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.failures['bank-complete'] = const FakePostgrestError(
      'invalid_state',
      '',
    );
    await zeni.openLink('/dev/bank/return?code=code-1&state=old');
    await zeni.see(
      "Linking with the bank didn't go through. Please try again.",
    );
  });

  testWidgets('an expired link says that nothing is fetched any more', (
    tester,
  ) async {
    final server = FakeSupabase();
    for (final row in server.data.connections) {
      if (row['id'] != DemoHousehold.onlineBank) continue;
      row['consent_expires_at'] = '2026-12-10T09:00:00Z';
      row['status'] = 'expired';
    }
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.see('Néo Banque: the link has expired, syncing has stopped');
  });

  testWidgets('pulling the accounts asks the banks', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    zeni.server.calls.clear();
    zeni.server.data.addTransaction(
      'just-paid',
      DemoHousehold.online,
      zeni.server.data.today,
      'CB GLACIER DES QUAIS',
      -650,
      'restaurants',
    );
    await tester.fling(find.text('Net worth'), const Offset(0, 400), 1000);
    await zeni.settle();
    expect(zeni.server.calls, contains('bank-sync'));
    await zeni.tap('Compte en ligne');
    await zeni.see('Glacier des Quais');
  });

  testWidgets('a bank that allows no more sync today says so', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    zeni.server.bankOutcome = 'rate_limited';
    await tester.fling(find.text('Net worth'), const Offset(0, 400), 1000);
    await zeni.settle();
    await zeni.see('Banks only allow a few syncs a day. Try again tomorrow.');
  });

  testWidgets('removing a bank removes its accounts and what came with them', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tap('Compte en ligne');
    await zeni.tapIcon('Account options');
    await zeni.tap('Remove this bank');
    await zeni.see(RegExp('Remove Néo Banque and its accounts from Zeni?'));
    await zeni.tap('Remove this bank');
    await zeni.see('Net worth');
    zeni
      ..dontSee('Compte en ligne')
      ..dontSee('Livret A');
    await zeni.see('Compte courant');
    await zeni.tap('All transactions');
    final shown = tester
        .widgetList<TransactionTile>(find.byType(TransactionTile))
        .map((tile) => tile.transaction.accountId);
    expect(shown, isNotEmpty);
    expect(shown, isNot(contains(DemoHousehold.online)));
  });
}
