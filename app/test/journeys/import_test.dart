import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/features/files/presentation/import_lines_sliver.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

import '../support/bank_files.dart';
import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// The files of the banks, brought into the accounts.
void main() {
  setUpAll(loadPhoneFonts);

  Iterable<Row> booked(FakeSupabase server, String account) =>
      server.data.transactions.where(
        (row) => row['account_id'] == account && row['status'] == 'booked',
      );

  Row account(FakeSupabase server, String id) =>
      server.data.accounts.singleWhere((row) => row['id'] == id);

  /// Asks for the import of a file into the account called [name].
  Future<void> import(ZeniTester zeni, String name) async {
    await zeni.openTab('Accounts');
    await zeni.tap(name);
    await zeni.tapIcon('Account options');
    await zeni.tap('Import a file');
  }

  Finder lineOf(String label) => find.ancestor(
    of: find.text(label),
    matching: find.byType(StatementLineTile),
  );

  bool isTicked(WidgetTester tester, String label) => tester
      .widget<Checkbox>(
        find.descendant(of: lineOf(label), matching: find.byType(Checkbox)),
      )
      .value!;

  testWidgets('a file fills an account kept by hand', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    // An account without operations offers it at once.
    await zeni.tap('Import a file');
    await zeni.see('4 new transactions');
    await zeni.see('PEA, from Dec 3, 2026 to Dec 14, 2026');
    await zeni.see('export.csv');
    // The balance was typed after the last of them.
    await zeni.see('Unchanged: it already counts them');
    await zeni.see('Carrefour Lyon');
    await zeni.see('CARTE 12/12/26 CARREFOUR LYON CB*1234');

    await zeni.tap('Add 4 transactions');
    // Back on the account, which now lives like the others.
    await zeni.see('4 transactions added');
    await zeni.see('PEA');
    await zeni.see('€5,632.10');
    expect(booked(zeni.server, DemoHousehold.pea), hasLength(4));
    await zeni.see('Carrefour Lyon');
    await zeni.openTab('Transactions');
    await zeni.tap('All accounts');
    await zeni.see('PEA');
  });

  testWidgets('an import is undone at once, or later', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    await zeni.tap('Add 4 transactions');
    await zeni.tap('Undo');
    await zeni.see('Import undone');
    expect(booked(zeni.server, DemoHousehold.pea), isEmpty);
    expect(account(zeni.server, DemoHousehold.pea)['balance_cents'], 563210);
    await zeni.see('€5,632.10');

    // Another day, from the options of the account.
    await zeni.tap('Import a file');
    await zeni.tap('Add 4 transactions');
    await zeni.wait(const Duration(seconds: 12));
    zeni.dontSee('Undo');
    await zeni.relaunch(after: const Duration(days: 1));
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    await zeni.tapIcon('Account options');
    await zeni.tap('Remove the file imported on Dec 16, 2026');
    await zeni.see(RegExp('^The 4 transactions this file added will go'));
    await zeni.tap('Remove');
    await zeni.see('Import undone');
    expect(booked(zeni.server, DemoHousehold.pea), isEmpty);
    await zeni.tapIcon('Account options');
    zeni.dontSee(RegExp('^Remove the file'));
  });

  testWidgets('what the account already has is left out', (tester) async {
    final zeni = await ZeniTester.start(tester);
    final server = zeni.server;
    final before = booked(server, DemoHousehold.checking).toList();
    final balance = account(server, DemoHousehold.checking)['balance_cents'];
    zeni.documents.put(
      'releve.csv',
      bankFileOf(
        before.take(30),
        others: [
          '12/09/2025;PRLV SEPA SPOTIFY FRANCE;-10,99',
          '05/09/2025;VIR SEPA LOYER SEPTEMBRE;-1 050,00',
          ';SOLDE PRECEDENT;1 204,55',
        ],
      ),
    );
    await import(zeni, 'Compte courant');
    await zeni.see('2 new transactions');
    await zeni.see('Unchanged: it already counts them');
    await zeni.see('Already in Zeni (30)');
    await zeni.tap('Lines left out (1)');
    await zeni.see('No date');

    // One of the new ones stays out: it was on another account.
    await zeni.tap('New (2)');
    expect(isTicked(tester, 'Loyer Septembre'), isTrue);
    await zeni.tap('Loyer Septembre');
    expect(isTicked(tester, 'Loyer Septembre'), isFalse);
    // One that Zeni takes for another comes in all the same.
    await zeni.tap('Already in Zeni (30)');
    final twin = tester
        .widgetList<StatementLineTile>(find.byType(StatementLineTile))
        .first;
    expect(twin.isAdded, isFalse);
    await zeni.tapOn(find.byWidget(twin));
    await zeni.tap('Add 2 transactions');
    await zeni.see('2 transactions added');

    final added = booked(
      server,
      DemoHousehold.checking,
    ).where((row) => !before.contains(row));
    expect(added.map((row) => row['raw_label']).toSet(), {
      'PRLV SEPA SPOTIFY FRANCE',
      twin.line.label,
    });
    expect(account(server, DemoHousehold.checking)['balance_cents'], balance);
  });

  testWidgets('nothing is added twice', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    // The server does it, and the network loses its answer.
    zeni.server.lostAnswers.add('import_lines');
    await zeni.tap('Add 4 transactions');
    await zeni.see(RegExp('^No connection'));
    expect(booked(zeni.server, DemoHousehold.pea), hasLength(4));
    zeni.server.lostAnswers.clear();
    // The page asked again what the account has: there is nothing left to
    // send, and the account shows what came.
    await zeni.see('Nothing new');
    zeni.dontSee(RegExp('^Add'));
    await zeni.back();
    await zeni.see('Carrefour Lyon');

    // The same file again brings nothing.
    await import(zeni, 'PEA');
    await zeni.see('Nothing new');
    await zeni.see('PEA, from Dec 3, 2026 to Dec 14, 2026');
    zeni
      ..dontSee(RegExp('^Add'))
      ..dontSee('Balance after the import');
    // Unless the user knows better.
    await zeni.tap('Carrefour Lyon');
    await zeni.see('Add 1 transaction');
  });

  testWidgets('what changes after a lost answer is not lost', (tester) async {
    final server = FakeSupabase();
    account(server, DemoHousehold.pea)['balance_at'] =
        '2026-12-04T09:00:00+00:00';
    final zeni = await ZeniTester.start(tester, server: server);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    await zeni.see('€2,345.67');
    server.lostAnswers.add('import_lines');
    await zeni.tap('Add 4 transactions');
    await zeni.see(RegExp('^No connection'));
    server.lostAnswers.clear();
    expect(booked(server, DemoHousehold.pea), hasLength(4));
    expect(account(server, DemoHousehold.pea)['balance_cents'], 234567);
    // Nothing is left that would send the same import with other choices,
    // and be told that the four came in.
    await zeni.see('Nothing new');
    zeni.dontSee(RegExp('^Add'));

    // What the user decides now is another import.
    await zeni.tap('Carrefour Lyon');
    await zeni.tap('Balance after the import');
    await zeni.tap('Another amount');
    await zeni.type('Amount', '-12.50');
    await zeni.tap('Apply');
    await zeni.tap('Add 1 transaction');
    await zeni.see('1 transaction added');
    expect(booked(server, DemoHousehold.pea), hasLength(5));
    expect(account(server, DemoHousehold.pea)['balance_cents'], -1250);
  });

  testWidgets('an import that never left is sent again', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    // The phone has not noticed yet that the network is gone.
    zeni.server.offline = true;
    await zeni.tap('Add 4 transactions');
    await zeni.see(RegExp('^No connection'));
    await zeni.see('Zeni could not compare it with your account');
    zeni.dontSee(RegExp('^Add'));
    expect(booked(zeni.server, DemoHousehold.pea), isEmpty);
    zeni.server.offline = false;
    await zeni.tap('Retry');
    await zeni.tap('Add 4 transactions');
    await zeni.see('4 transactions added');
    expect(booked(zeni.server, DemoHousehold.pea), hasLength(4));
  });

  testWidgets('the account shows what came in without an answer', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    // The import is done, then the network is gone for good.
    zeni.server.lostAnswers.add('import_lines');
    zeni.server.failures['preview_import'] = const FakePostgrestError.invalid(
      'not today',
    );
    await zeni.tap('Add 4 transactions');
    await zeni.see('Zeni could not compare it with your account');
    zeni.server.lostAnswers.clear();
    zeni.server.failures.clear();
    await zeni.tap('Retry');
    await zeni.see('Nothing new');
    await zeni.back();
    await zeni.see('Carrefour Lyon');
  });

  testWidgets('another file comes in after a lost answer', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    zeni.server.lostAnswers.add('import_lines');
    await zeni.tap('Add 4 transactions');
    await zeni.see(RegExp('^No connection'));
    zeni.server.lostAnswers.clear();
    zeni.documents.put(
      'avant.csv',
      bankFileOf(const [], others: ['12/10/2025;PRLV SPOTIFY;-10,99']),
    );
    await zeni.tapIcon('Choose another file');
    await zeni.tap('Add 1 transaction');
    await zeni.see('1 transaction added');
    expect(booked(zeni.server, DemoHousehold.pea), hasLength(5));
  });

  testWidgets('the balance is the one the user prefers', (tester) async {
    final server = FakeSupabase();
    account(server, DemoHousehold.pea)['balance_at'] =
        '2026-12-04T09:00:00+00:00';
    final zeni = await ZeniTester.start(tester, server: server);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    await import(zeni, 'PEA');
    // The one of the bank, unless it says nothing or is older.
    await zeni.see('From the file, on Dec 14, 2026');
    await zeni.see('€2,345.67');
    await zeni.tap('Balance after the import');
    await zeni.tap('Current balance and new transactions');
    await zeni.see('€6,201.87');
    // It follows what is added.
    await zeni.tap('Carrefour Lyon');
    await zeni.see('€6,247.54');
    await zeni.tap('Carrefour Lyon');
    await zeni.tap('Balance after the import');
    await zeni.tap('Another amount');
    await zeni.type('Amount', 'a lot');
    await zeni.tap('Apply');
    await zeni.see(RegExp('^Enter an amount'));
    await zeni.type('Amount', '-12.50');
    await zeni.tap('Apply');
    await zeni.see('Typed by you');
    await zeni.see('-€12.50');
    await zeni.tap('Add 4 transactions');
    await zeni.see('4 transactions added');
    await zeni.see('-€12.50');
    expect(account(server, DemoHousehold.pea)['balance_cents'], -1250);
  });

  testWidgets('a file that does not come', (tester) async {
    final zeni = await ZeniTester.start(tester);
    // The user closes the list of files: the page tells where to find one.
    await import(zeni, 'PEA');
    await zeni.see(RegExp("^On your bank's website, open the account"));
    await zeni.tap('Choose a file');
    await zeni.see(RegExp('^Ask for the CSV format'));

    zeni.documents.next = const UnreadDocument();
    await zeni.tap('Choose a file');
    await zeni.see('This file could not be opened');
    zeni.documents.next = const UnreadDocument(isTooBig: true);
    await zeni.tap('Choose another file');
    await zeni.see('This file is too long');
    zeni.documents.put('releve.pdf', '%PDF-1.7');
    await zeni.tap('Choose another file');
    await zeni.see('This is not a CSV file');
    zeni.documents.put('recette.csv', 'farine;200\nsucre;100\n');
    await zeni.tap('Choose another file');
    await zeni.see('No transaction in this file');
    // Changing one's mind changes nothing.
    zeni.documents.next = null;
    await zeni.tap('Choose another file');
    await zeni.see('No transaction in this file');
    zeni.documents.put('export.csv', bankFiles['Fortuneo']!);
    await zeni.tap('Choose another file');
    await zeni.see('4 new transactions');
  });

  testWidgets('a file that does not tell its columns', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put(
      'mes frais.csv',
      'Date;Quoi;Prix;Nombre\n'
          '11/12/2026;Cinema;24;2\n'
          '10/12/2026;Librairie;18;1\n'
          '03/12/2026;Coiffeur;32;1\n',
    );
    await import(zeni, 'PEA');
    await zeni.see('Which column holds the amounts?');
    await zeni.tap('Prix');
    await zeni.see('3 new transactions');
    await zeni.see('+€24.00');
    // What is spent is written without a sign.
    await zeni.see(RegExp('^Nearly every transaction of this file'));
    await zeni.tap('Swap the signs');
    await zeni.see('-€24.00');
    zeni.dontSee(RegExp('^Nearly every transaction of this file'));

    // The days could be read the other way round.
    await zeni.see('Friday, December 11');
    await zeni.tap('mes frais.csv');
    await zeni.see('How Zeni reads this file');
    await zeni.see('11/12/2026 is read Dec 11, 2026');
    await zeni.tap('Month before the day');
    await zeni.see('11/12/2026 is read Nov 12, 2026');
    await zeni.tap('Amount');
    await zeni.tap('Nombre');
    await zeni.see('-€2.00');
    await zeni.back();
    await zeni.see('Thursday, November 12');
    await zeni.see('PEA, from Mar 12, 2026 to Nov 12, 2026');
  });

  testWidgets('the network comes and goes', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put('export.csv', bankFiles['BoursoBank']!);
    zeni.server.failures['preview_import'] = const FakePostgrestError.invalid(
      'not today',
    );
    await import(zeni, 'PEA');
    await zeni.see('Zeni could not compare it with your account');
    zeni.server.failures.clear();
    await zeni.tap('Retry');
    await zeni.see('4 new transactions');
    await zeni.back();

    // Without a network, there is nothing to start.
    await zeni.loseNetwork();
    await zeni.tap('Import a file');
    await zeni.see(RegExp('^This waits for the connection'));
  });

  testWidgets('a server that knows no import yet', (tester) async {
    final server = FakeSupabase();
    server.missing.add('account_imports');
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    await zeni.see('Update the balance');
    zeni.dontSee('Import a file');
    await zeni.tapIcon('Account options');
    zeni.dontSee('Import a file');
  });

  testWidgets('what Zeni knows how to sort is sorted', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.documents.put(
      'releve.csv',
      'Date;Libellé;Montant\n'
          '02/09/2025;CB CARREFOUR MARKET LYON 02/09;-31,20\n'
          '01/09/2025;VIR INCONNU;12,00\n',
    );
    await import(zeni, 'PEA');
    await zeni.tap('Add 2 transactions');
    await zeni.see('Carrefour Market Lyon');
    Finder tile(String title) => find.ancestor(
      of: find.text(title),
      matching: find.byType(TransactionTile),
    );
    expect(
      find.descendant(
        of: tile('Carrefour Market Lyon'),
        matching: find.text('Groceries'),
      ),
      findsOne,
    );
    expect(
      find.descendant(of: tile('Inconnu'), matching: find.text('To sort')),
      findsOne,
    );
  });
}
