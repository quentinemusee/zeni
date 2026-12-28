import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/features/files/domain/entities/file_text.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// What Zeni knows, saved in files.
void main() {
  setUpAll(loadPhoneFonts);

  /// The rows below the names of the columns of the saved file [name].
  List<List<String>> rowsOf(
    ZeniTester zeni,
    String name, {
    String separator = ',',
  }) => readCells(
    decodeText(zeni.documents.saved.values.last[name]!)!,
    separator,
  ).skip(1).toList();

  /// Splits a transaction of the current account between two categories.
  Row splitOne(FakeSupabase server) {
    final data = server.data;
    final row = data.transactions.firstWhere(
      (row) =>
          row['account_id'] == DemoHousehold.checking &&
          row['raw_label'] == 'CB DECATHLON BRON',
    );
    data.splits.removeWhere((split) => split['transaction_id'] == row['id']);
    const space = DemoHousehold.meSpace;
    data
      ..addSplit(row, space, DemoHousehold.category(space, 'sport'), -5000)
      ..addSplit(row, space, DemoHousehold.category(space, 'gifts'), -2499)
      ..countSplits(row);
    return row;
  }

  testWidgets('everything goes into files, from the settings', (tester) async {
    final server = FakeSupabase();
    splitOne(server);
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Export my data');
    await zeni.see(RegExp('^Saved. Nothing protects this file'));

    expect(zeni.documents.saved.keys.single, 'zeni-2026-12-16.zip');
    expect(zeni.documents.saved.values.single.keys, [
      'transactions.csv',
      'accounts.csv',
      'budgets.csv',
      'goals.csv',
      'regular-payments.csv',
      'rules.csv',
      'settlements.csv',
    ]);
    // Each category adds up: a split transaction has a row for each.
    final transactions = rowsOf(zeni, 'transactions.csv');
    expect(transactions.where((row) => row[2] == 'Decathlon Bron').take(2), [
      [
        '2026-12-14', 'Compte courant', 'Decathlon Bron', '-50.00', //
        'EUR', 'Leisure', 'Sport', '1 of 2', '', '', '', 'Booked', //
        'CB DECATHLON BRON', 'Personal',
      ],
      [
        '2026-12-14', 'Compte courant', 'Decathlon Bron', '-24.99', //
        'EUR', 'Shopping', 'Gifts', '2 of 2', '', '', '', 'Booked', //
        'CB DECATHLON BRON', 'Personal',
      ],
    ]);
    // What somebody else paid for the group says who.
    expect(
      transactions.firstWhere((row) => row[2] == 'IKEA Lyon').sublist(9, 11),
      ['Maison', 'Alex Martin'],
    );
    expect(rowsOf(zeni, 'accounts.csv').first, [
      'Compte courant', 'Current account', 'Banque des Alpes', //
      'FR76 •••• 4821', '1846.32', 'EUR', '2026-12-16', 'Personal',
    ]);
    expect(rowsOf(zeni, 'budgets.csv').first, [
      'All spending', '', '1900.00', '0.00', '1438.40', '461.60', 'EUR', //
      '2026-12-01', 'Personal',
    ]);
    expect(rowsOf(zeni, 'goals.csv').last, [
      'Voyage au Japon',
      '3500.00',
      '1240.00',
      'EUR',
      '2027-10-01',
      'Personal',
    ]);
    expect(rowsOf(zeni, 'regular-payments.csv').last, [
      'Taxe foncière', '960.00', 'EUR', '1', '2027-10-15', //
      'Bank and taxes', 'Taxes', '160.00', 'Maison',
    ]);
    expect(rowsOf(zeni, 'rules.csv').last, [
      'PRLV SEPA EDF CLIENTS',
      'Yes',
      'Housing',
      'Energy',
      'Personal',
    ]);
    expect(rowsOf(zeni, 'settlements.csv').single, [
      '2026-11-30',
      'Alex Martin',
      'Camille Moreau',
      '42.00',
      'EUR',
      'Maison',
    ]);
  });

  for (final (language, settings, export) in [
    ('en', 'Profile and settings', 'Export my data'),
    ('fr', 'Profil et paramètres', 'Exporter mes données'),
  ]) {
    testWidgets('every table is whole ($language)', (tester) async {
      final zeni = await ZeniTester.start(tester, locale: Locale(language));
      await zeni.tapIcon(settings);
      await zeni.tap(export);
      final files = zeni.documents.saved.values.single;
      expect(files, hasLength(7));
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        final rows = readCells(
          decodeText(bytes)!,
          language == 'fr' ? ';' : ',',
        );
        expect(
          rows.map((row) => row.length).toSet(),
          hasLength(1),
          reason: '$name has as many cells as columns in each row',
        );
      }
    });
  }

  testWidgets('the transactions of the list become a table', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.type('Lidl, > 50 €, November…', 'carrefour');
    await zeni.tapIcon('Show menu');
    await zeni.tap(RegExp(r'^Export these \d+ transactions$'));
    await zeni.see(RegExp('^Saved'));
    expect(
      zeni.documents.saved.keys.single,
      'zeni-transactions-2026-12-16.csv',
    );
    final rows = rowsOf(zeni, 'transactions.csv');
    expect(rows.length, greaterThan(1));
    expect(rows.map((row) => row[2]), everyElement(startsWith('Carrefour')));
    // The search is still there, and so is the way to clear it.
    await zeni.tapIcon('Clear the search');
    await zeni.see('TotalEnergies Lyon');
  });

  testWidgets('Zeni reads the tables it writes', (tester) async {
    final server = FakeSupabase();
    splitOne(server);
    final zeni = await ZeniTester.start(
      tester,
      server: server,
      locale: const Locale('fr'),
    );
    await zeni.openTab('Comptes');
    await zeni.tap('Compte courant');
    await zeni.tapIcon('Options du compte');
    await zeni.tap(RegExp(r'^Exporter ces \d+ opérations$'));
    await zeni.see(RegExp('^Enregistré'));
    final MapEntry(:key, :value) = zeni.documents.saved.entries.single;
    expect(key, 'zeni-operations-2026-12-16.csv');

    final kept = [
      for (final row in server.data.transactions)
        if (row['account_id'] == DemoHousehold.checking) row,
    ];
    final booked = kept.where((row) => row['status'] == 'booked').length;
    zeni.documents.next = ReadDocument(value.values.single, name: key);
    await zeni.tapIcon('Options du compte');
    await zeni.tap('Importer un fichier');
    // Nothing twice, not even what is split into two rows.
    await zeni.see('Rien de nouveau');
    await zeni.see('Déjà dans Zeni ($booked)');
    await zeni.see('Lignes ignorées (${kept.length - booked})');
  });

  testWidgets('works without the network', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Export my data');
    await zeni.see(RegExp('^Saved'));
    expect(zeni.documents.saved, hasLength(1));
  });

  testWidgets('the transactions of an account too', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    await zeni.openTab('Accounts');
    await zeni.tap('Compte courant');
    await zeni.tapIcon('Account options');
    await zeni.tap(RegExp(r'^Export these \d+ transactions$'));
    await zeni.see(RegExp('^Saved'));
    expect(
      zeni.documents.saved.keys.single,
      'zeni-transactions-2026-12-16.csv',
    );
    expect(
      rowsOf(zeni, 'transactions.csv').map((row) => row[1]),
      everyElement('Compte courant'),
    );
  });

  testWidgets('an account is not changed without the network', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    for (final option in [
      'Change type',
      'Edit',
      'Import a file',
      'Shown in Maison',
      'Move to a space',
      'Delete',
    ]) {
      await zeni.tapIcon('Account options');
      await zeni.tap(option);
      await zeni.see(RegExp('^You can look at everything'));
      // Nothing was asked that would not be done.
      expect(find.byType(Dialog), findsOne, reason: option);
      await zeni.tap('Close');
      expect(find.byType(Dialog), findsNothing, reason: option);
    }
  });

  testWidgets('says when a file was not saved', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    zeni.documents.outcome = SaveOutcome.cancelled;
    await zeni.tap('Export my data');
    expect(find.byType(SnackBar), findsNothing);
    zeni.documents.outcome = SaveOutcome.failed;
    await zeni.tap('Export my data');
    await zeni.see('The file could not be saved there. Try somewhere else.');
  });

  testWidgets('has nothing to save for a new user', (tester) async {
    final server = FakeSupabase();
    server.data
      ..forgetCamille()
      ..welcomeCamille();
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Export my data');
    await zeni.see('There is nothing to export yet.');
    expect(zeni.documents.saved, isEmpty);
  });

  testWidgets('is offered before the account is deleted', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Delete my account');
    await zeni.tap('Export my data');
    await zeni.see(RegExp('^Saved'));
  });
}
