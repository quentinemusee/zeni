import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show EditableText, TextField;
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Finding, understanding and correcting operations.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> open(WidgetTester tester, {FakeSupabase? server}) async {
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Transactions');
    return zeni;
  }

  List<AccountTransaction> shown(WidgetTester tester) => [
    for (final tile in tester.widgetList<TransactionTile>(
      find.byType(TransactionTile),
    ))
      tile.transaction,
  ];

  const search = 'Lidl, > 50 €, November…';

  testWidgets('a payment Zeni guessed is told as such, and can be dismissed', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('Coming up');
    await zeni.see('+€2,057.26 expected');
    // Who says so: the bank, for what it has not booked yet, or Zeni.
    await zeni.see('Announced by your bank');
    await zeni.see(RegExp(r'Dec 16 · Pending$'));
    await zeni.see('Expected by Zeni');
    await zeni.see('In 6 days · guessed by Zeni');
    await zeni.see('In 7 days · Yearly expense');
    // What the bank made as a transfer or a direct debit is no guess.
    await zeni.see(RegExp('monthly transfer'));
    await zeni.see(RegExp('monthly direct debit'));
    await zeni.tap(RegExp('monthly direct debit'));
    await zeni.see(RegExp('Your bank made this operation once a month'));
    await zeni.back();

    await zeni.tap('In 6 days · guessed by Zeni');
    await zeni.see(RegExp('Your bank does not announce this operation'));
    await zeni.tap('Stop expecting it');
    await zeni.see('No longer expected');
    zeni
      ..dontSee('In 6 days · guessed by Zeni')
      ..dontSee('+€2,057.26 expected');

    await zeni.tap('Undo');
    await zeni.see('In 6 days · guessed by Zeni');
    await zeni.see('+€2,057.26 expected');

    // Dismissed for good, it waits in a list, where it is put back.
    await zeni.tap('In 6 days · guessed by Zeni');
    await zeni.tap('Stop expecting it');
    zeni.dontSee('In 6 days · guessed by Zeni');
    await zeni.tap('Dismissed payments');
    await zeni.see(RegExp('Zeni no longer expects them'));
    await zeni.tap('Put back');
    // The list closes with its last line.
    zeni.dontSee('Put back');
    await zeni.see('In 6 days · guessed by Zeni');
    zeni.dontSee('Dismissed payments');

    // Without a connection, nothing is dismissed.
    await zeni.loseNetwork();
    await zeni.tap('In 6 days · guessed by Zeni');
    await zeni.tap('Stop expecting it');
    await zeni.see(RegExp('connection'));
  });

  testWidgets('a search looks at names, amounts and dates, everywhere', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.see('December');

    await zeni.type(search, 'lidl');
    await zeni.see('All dates');
    expect(shown(tester), isNotEmpty);
    expect(shown(tester).every((t) => t.rawLabel.contains('LIDL')), isTrue);

    await zeni.type('lidl', '> 700');
    await zeni.see('700.00 or more');
    expect(shown(tester), isNotEmpty);
    expect(shown(tester).every((t) => t.amount.cents.abs() >= 70000), isTrue);

    await zeni.type('> 700', 'november lidl');
    await zeni.see('November 2026');
    expect(
      shown(tester)
          .every((t) => t.bookedAt.month == 11 && t.rawLabel.contains('LIDL')),
      isTrue,
    );

    await zeni.type('november lidl', 'nothing reads like this');
    await zeni.see('No transaction matches.');

    // The month comes back with the end of the search.
    await zeni.tapIcon('Clear the search');
    await zeni.see('December');
  });

  testWidgets('the categories and the accounts can be searched too', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.type(search, 'restaurants');
    expect(shown(tester), isNotEmpty);
    expect(
      shown(tester).every((t) => t.categoryId!.endsWith('/restaurants')),
      isTrue,
    );
    await zeni.type('restaurants', 'livret');
    expect(shown(tester), isNotEmpty);
  });

  testWidgets('a correction applies to the identical ones and to the budgets', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('Le Comptoir');
    await zeni.tap('Category');
    await zeni.tap('Restaurants');
    await zeni.see('Apply to the identical transactions?');
    await zeni.see(RegExp('^2 other transactions have the same label'));
    await zeni.tap('Apply to all');
    expect(
      {
        for (final row in zeni.server.data.transactions)
          if ('${row['raw_label']}'.contains('LE COMPTOIR')) row['category_id'],
      },
      {DemoHousehold.category(DemoHousehold.meSpace, 'restaurants')},
    );
    await zeni.back();
    await zeni.see('Category saved');

    // The budget moves with it.
    await zeni.openTab('Budget');
    await zeni.see(RegExp(r'^€11[34](\.\d\d)? of €60$'));
  });

  testWidgets('a correction for this one only leaves the others', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('Le Comptoir');
    await zeni.tap('Category');
    await zeni.tap('Gifts');
    await zeni.tap('This one only');
    expect(
      [
        for (final row in zeni.server.data.transactions)
          if ('${row['raw_label']}'.contains('LE COMPTOIR'))
            '${row['category_id']}'.split('/').last,
      ]..sort(),
      ['gifts', 'uncategorized', 'uncategorized'],
    );
  });

  testWidgets('a purchase is split, the first part keeps the rest', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('Decathlon Bron');
    await zeni.tap('Split');
    await zeni.see('Decathlon Bron, €74.99 to split');
    // What it already is keeps the rest.
    await zeni.tap('Uncategorized');
    await zeni.tap('Sport');
    await zeni.type('Amount', '100');
    await zeni.see('The parts exceed the amount of the transaction.');
    await zeni.type('Amount', '30');
    zeni.dontSee('The parts exceed the amount of the transaction.');
    await zeni.see('€44.99');
    await zeni.tap('Category');
    await zeni.tap('Gifts');
    await zeni.tap('Save');

    final id = zeni.server.data.transactions.firstWhere(
      (row) => '${row['raw_label']}'.contains('DECATHLON'),
    )['id'];
    expect(
      {
        for (final split in zeni.server.data.splits)
          if (split['transaction_id'] == id)
            '${split['category_id']}'.split('/').last: split['amount_cents'],
      },
      {'sport': -4499, 'gifts': -3000},
    );
    await zeni.see('Transactions');
    await zeni.tap('Decathlon Bron');
    await zeni.see('-€44.99');
    await zeni.see('-€30.00');

    // Opened again, it shows the parts as they are.
    await zeni.tap('Split');
    await zeni.see('€44.99');
    expect(find.widgetWithText(TextField, '30.00'), findsOneWidget);
  });

  testWidgets('removing a part of a split leaves the others alone', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapOn(find.text('Decathlon Bron').first);
    await zeni.tap('Split');
    await zeni.type('Amount', '10');
    await zeni.tap('Add a part');
    await tester.enterText(find.byType(TextField).last, '20');
    await zeni.settle();
    await zeni.see('€44.99');

    // The cursor is in the last one, the first one goes.
    await zeni.tapOn(find.byTooltip('Delete').first);
    await zeni.see('€54.99');
    final left = tester.widget<EditableText>(find.byType(EditableText));
    expect(left.controller.text, '20');
    expect(left.focusNode.hasFocus, isTrue);
    expect(left.controller.selection.isValid, isTrue);
  });

  testWidgets('a month bar and the arrows walk through the months', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Previous period');
    await zeni.see('November');
    expect(shown(tester).every((t) => t.bookedAt.month == 11), isTrue);
    await zeni.tapIcon('Next period');
    await zeni.see('December');
  });

  testWidgets('the previous times of a merchant come with the detail', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('EDF Clients');
    await zeni.see('Previous times');
    await zeni.tap('All the transactions of EDF Clients');
    await zeni.see('All dates');
    expect(shown(tester).every((t) => t.rawLabel.contains('EDF')), isTrue);
    await zeni.see(RegExp(r'^1\d transactions$'));
    await zeni.tapIcon('Clear the search');
    await zeni.see('December');
  });

  testWidgets('a rule can be written by hand, or given up', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Show menu');
    await zeni.tap('Rules');
    final before = zeni.server.data.rules.length;
    await zeni.tap('New rule');
    await zeni.tap('Cancel');
    expect(zeni.server.data.rules, hasLength(before));

    await zeni.tap('New rule');
    await zeni.type('The label contains', 'decathlon');
    await zeni.tap('Choose a category');
    await zeni.tap('Sport');
    await zeni.see('DECATHLON');
    expect(zeni.server.data.rules, hasLength(before + 1));
    await zeni.tapOn(find.byTooltip('Delete').first);
    await zeni.tap('Delete');
    expect(zeni.server.data.rules, hasLength(before));
  });

  testWidgets('a label is told without the oddities of the bank', (
    tester,
  ) async {
    final server = FakeSupabase();
    for (final (index, label) in const [
      r'BOULANGERIE\FREJUS LA\ FR',
      // The bank cut the name of who it was sent to at 24 characters.
      'VIR INST MONSIEUR MARTINO ALEXAND',
      'VIR SEPA DE MONSIEUR MARTINO ALEXANDRE',
    ].indexed) {
      server.data.addTransaction(
        'odd-$index',
        DemoHousehold.checking,
        server.data.today,
        label,
        -1000 - index,
        'groceries',
      );
    }
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Transactions');
    await zeni.tap('Boulangerie Frejus');
    await zeni.see('BOULANGERIE FREJUS LA FR');
    await zeni.back();
    expect(find.text('Monsieur Martino Alexandre'), findsNWidgets(2));
    zeni.dontSee('Monsieur Martino Alexand');
  });

  testWidgets('a purchase leads to its account', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('EDF Clients');
    await zeni.tap('Account');
    await zeni.see('€1,782.92');
    await zeni.scrollTo(find.byTooltip('Account options'));
  });

  testWidgets('a correction the server refuses changes nothing', (
    tester,
  ) async {
    // A server that takes nothing late is asked as ever, and waited for.
    final zeni = await open(
      tester,
      server: FakeSupabase()..missing.add('offline_kinds'),
    );
    zeni.server.failures['set_transaction_category'] =
        const FakePostgrestError.forbidden();
    await zeni.tap('Decathlon Bron');
    await zeni.tap('Category');
    await zeni.tap('Sport');
    // Said in the sheet, not behind it.
    await zeni.see('Your session has expired. Please sign in again.');
    await zeni.see('To sort');
  });
}
