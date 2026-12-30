import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;
import 'package:zeni/core/platform/documents.dart';

import '../support/bank_files.dart';
import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// The files that other apps open with Zeni, or share with it.
void main() {
  setUpAll(loadPhoneFonts);

  Iterable<Row> booked(FakeSupabase server, String account) =>
      server.data.transactions.where(
        (row) => row['account_id'] == account && row['status'] == 'booked',
      );

  /// Another app opens a file with Zeni, while it runs.
  Future<void> open(ZeniTester zeni, String name, String text) async {
    zeni.documents.open(name, text);
    await zeni.settle();
  }

  /// The accounts the page proposes, from the first.
  List<String> proposed(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      (tile.title! as Text).data!,
  ];

  testWidgets('a file finds its account', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tap('Le Comptoir');
    await zeni.see('Previous times');
    await open(
      zeni,
      'releve.csv',
      bankFileOf(
        booked(zeni.server, DemoHousehold.checking).take(12),
        others: ['12/09/2025;PRLV SEPA SPOTIFY FRANCE;-10,99'],
      ),
    );
    await zeni.see('Which account is it for?');
    zeni.dontSee('Previous times');
    await zeni.see('releve.csv');
    await zeni.see('12 of its transactions are already there');
    expect(proposed(tester).first, 'Compte courant');
    // The card has no operation of its own, and Alex keeps theirs.
    expect(proposed(tester), isNot(contains('Carte Visa')));
    expect(proposed(tester), isNot(contains('Compte Alex')));

    await zeni.tap('Compte courant');
    await zeni.see('1 new transaction');
    await zeni.see('releve.csv');
    await zeni.tap('Add 1 transaction');
    // On the account that got it, among the others.
    await zeni.see('1 transaction added');
    await zeni.see('€1,782.92');
    await zeni.back();
    await zeni.see('Livret A');
    await zeni.see('PEA');
  });

  testWidgets('a file goes to the wrong account', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.tap('Compte joint');
    await zeni.see('Compte joint, from Dec 3, 2026 to Dec 14, 2026');
    // Back asks again, and still has the file.
    await zeni.back();
    await zeni.see('Which account is it for?');
    await zeni.tap('PEA');
    await zeni.see('PEA, from Dec 3, 2026 to Dec 14, 2026');
    await zeni.tap('Add 4 transactions');
    await zeni.see('4 transactions added');
    await zeni.see('€5,632.10');
    // The question is over.
    await zeni.back();
    zeni.dontSee('Which account is it for?');
    await zeni.see('Livret A');
    expect(booked(zeni.server, DemoHousehold.pea), hasLength(4));
  });

  testWidgets('a file opens Zeni', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.relaunch(
      locks: true,
      closed: () => zeni.documents.open('n26.csv', bankFiles['N26']!),
    );
    expect(zeni.deviceAuth.asked, ['Unlock Zeni']);
    await zeni.see('Which account is it for?');
    // No account knows it: those that no bank fills come first.
    expect(proposed(tester).first, 'PEA');
    expect(proposed(tester).last, 'A new account');
    await zeni.back();
    await zeni.see('Hello Camille');
  });

  testWidgets('a file waits for who has to sign in', (tester) async {
    final zeni = await ZeniTester.start(tester, signedIn: false);
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.tap('Continue with Google');
    await zeni.see('Which account is it for?');
    expect(proposed(tester).first, 'PEA');
  });

  testWidgets('a file may be of an account Zeni does not know', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.tap('A new account');
    // Not that one after all.
    await zeni.back();
    await zeni.see('Which account is it for?');
    await zeni.tap('A new account');
    await zeni.type('Name', 'N26');
    await zeni.type('Balance', '2345.67');
    await zeni.tap('Save');
    await zeni.see('4 new transactions');
    await zeni.see('N26, from Dec 3, 2026 to Dec 14, 2026');
    await zeni.tap('Add 4 transactions');
    await zeni.see('4 transactions added');
    await zeni.see('€2,345.67');
    await zeni.see('Carrefour Lyon');
    await zeni.back();
    await zeni.see('Livret A');
  });

  testWidgets('a file may be of the account of a group', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await open(
      zeni,
      'commun.csv',
      bankFileOf(
        booked(zeni.server, DemoHousehold.joint).take(5),
        others: ['12/09/2025;PRLV SEPA EDF;-80,00'],
      ),
    );
    await zeni.see('5 of its transactions are already there');
    expect(proposed(tester).first, 'Compte joint');
    // Where the others are tells them apart.
    await zeni.see(RegExp('^Personal · '));
    await zeni.tap('Compte joint');
    await zeni.see('1 new transaction');
    await zeni.tap('Add 1 transaction');
    await zeni.see('1 transaction added');
    await zeni.see('Compte joint');
    // Zeni now shows the group.
    await zeni.openTab('Home');
    await zeni.see('Maison');
  });

  testWidgets('a file leads to its account from the page of another', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    await zeni.see('€5,632.10');
    await zeni.tapOn(find.widgetWithText(ChoiceChip, 'Livret A'));
    zeni.dontSee('€5,632.10');
    await open(zeni, 'pea.csv', bankFiles['BoursoBank']!);
    await zeni.tap('PEA');
    await zeni.see('4 new transactions');

    // Another one, while the first is on the screen.
    await open(
      zeni,
      'autre.csv',
      'Date;Libellé;Montant\n02/12/2026;DIVIDENDES;31,20\n',
    );
    await zeni.see('Which account is it for?');
    await zeni.tap('PEA');
    await zeni.see('1 new transaction');
    await zeni.see('autre.csv');
    await zeni.tap('Add 1 transaction');
    await zeni.see('1 transaction added');
    await zeni.see('€5,632.10');
    expect(booked(zeni.server, DemoHousehold.pea), hasLength(1));
  });

  testWidgets('a file that brings nothing', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await open(zeni, 'releve.pdf', '%PDF-1.7');
    await zeni.see('This is not a CSV file');
    zeni.documents.put('n26.csv', bankFiles['N26']!);
    await zeni.tap('Choose another file');
    await zeni.see('Which account is it for?');
    await zeni.back();

    for (final (isTooBig, message) in [
      (false, 'This file could not be opened'),
      (true, 'This file is too long'),
    ]) {
      zeni.documents.openDocument(UnreadDocument(isTooBig: isTooBig));
      await zeni.settle();
      await zeni.see(message);
      await zeni.back();
      await zeni.see('Hello Camille');
    }
  });

  testWidgets('a file without a network', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.see('Which account is it for?');
    await zeni.loseNetwork();
    await zeni.tap('PEA');
    await zeni.see(RegExp('^This waits for the connection'));
    await zeni.tap('Close');
    await zeni.back();
    // The user learns it before they choose anything.
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.see(RegExp('^This waits for the connection'));
    zeni.dontSee('Which account is it for?');
  });

  testWidgets('a server that knows no import yet', (tester) async {
    final server = FakeSupabase();
    server.missing.add('account_imports');
    final zeni = await ZeniTester.start(tester, server: server);
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.see('Importing files is coming soon');
    zeni.dontSee('Which account is it for?');
    await zeni.back();
    await zeni.openTab('Accounts');
    await zeni.tap('Add');
    await zeni.see('Link a bank');
    zeni.dontSee('Import a file');
  });

  testWidgets('a server that does not tell whether it knows imports', (
    tester,
  ) async {
    // After an update of the app, the cache is empty: only the server knows.
    final server = FakeSupabase();
    server.failures['account_imports'] = const FakePostgrestError(
      'XX000',
      'down',
    );
    final zeni = await ZeniTester.start(tester, server: server);
    await open(zeni, 'n26.csv', bankFiles['N26']!);
    await zeni.see('Zeni could not prepare the import');
    await zeni.see('Something went wrong. Please try again.');
    zeni
      ..dontSee('Importing files is coming soon')
      ..dontSee('Which account is it for?');

    // Still down, then back.
    await zeni.tap('Retry');
    await zeni.see('Zeni could not prepare the import');
    server.failures.clear();
    await zeni.tap('Retry');
    await zeni.see('Which account is it for?');
    expect(proposed(tester).first, 'PEA');
  });

  testWidgets('an account starts from a file', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tap('Add');
    await zeni.tap('Import a file');
    // The list of files was closed: the page tells where to find one.
    await zeni.see(RegExp("^On your bank's website, open the account"));
    zeni.documents.put('n26.csv', bankFiles['N26']!);
    await zeni.tap('Choose a file');
    await zeni.see('Which account is it for?');
    await zeni.tap('PEA');
    await zeni.see('4 new transactions');
  });
}
