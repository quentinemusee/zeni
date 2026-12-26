import 'package:flutter_test/flutter_test.dart';

import '../support/demo_household.dart';
import '../support/zeni_tester.dart';

/// Without a network, everything already fetched stays readable, and nothing
/// pretends to be saved.
void main() {
  setUpAll(loadPhoneFonts);

  const offline = 'No connection. Check your network and try again.';

  Future<ZeniTester> open(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.offline = true;
    return zeni;
  }

  testWidgets('every tab stays readable', (tester) async {
    final zeni = await open(tester);
    await zeni.see('€1,438 spent of €1,900');
    await zeni.openTab('Accounts');
    await zeni.see('Livret A');
    await zeni.tap('Compte courant');
    await zeni.see('Carrefour Drive Ecully');
    await zeni.openTab('Transactions');
    await zeni.see('Le Comptoir');
    await zeni.type('Lidl, > 50 €, November…', 'lidl');
    await zeni.see('Lidl Villeurbanne');
    await zeni.openTab('Budget');
    await zeni.see('Restaurants');
    await zeni.openTab('Home');
    await zeni.tap('Maison');
    await zeni.see('You owe €53.53 to Alex Martin');
  });

  testWidgets('coming back to the app tells that nothing is new', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.leaveFor(const Duration(minutes: 10));
    await zeni.see(offline);
    await zeni.see('€1,438 spent of €1,900');

    zeni.server.offline = false;
    await zeni.tap('Retry');
    zeni.dontSee(offline);
  });

  testWidgets('a category is not changed', (tester) async {
    final zeni = await open(tester);
    await zeni.openTab('Transactions');
    await zeni.tapOn(find.text('Decathlon Bron').first);
    await zeni.tap('Category');
    await zeni.tap('Sport');
    await zeni.see(offline);
    await zeni.see('To sort');
  });

  testWidgets('a budget keeps its form open', (tester) async {
    final zeni = await open(tester);
    await zeni.openTab('Budget');
    await zeni.tap('Restaurants');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '100');
    await zeni.tap('Save');
    await zeni.see(offline);
    // What was typed is still there to try again.
    await zeni.see('100');
    zeni.server.offline = false;
    await zeni.tap('Save');
    await zeni.see('€35.11 left');
  });

  testWidgets('a debt stays due', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Maison');
    await zeni.tap('Settle');
    await zeni.tapOn(find.text('Settle').last);
    await zeni.see(offline);
    await zeni.see('You owe €53.53 to Alex Martin');
    expect(zeni.server.data.settlements, hasLength(1));
  });

  testWidgets('a decision of the quick sort comes back', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('8 transactions to sort');
    await zeni.see('Le Comptoir');
    final before = zeni.server.data.transactions
        .where((row) => row['category_id'] == null)
        .length;
    await zeni.tap('Another category');
    await zeni.tap('Restaurants');
    await zeni.wait(const Duration(seconds: 5));
    await zeni.see(offline);
    expect(
      zeni.server.data.transactions.where((row) => row['category_id'] == null),
      hasLength(before),
    );
  });

  testWidgets('a group is not joined twice for a slow answer', (tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.offline = true;
    await zeni.tapIcon('Add a shared space');
    await zeni.tap('Create a shared space');
    await zeni.type('Name of the shared space', 'Colocation');
    await zeni.tap('Save');
    await zeni.see(offline);
    zeni.dontSee('Colocation');
    expect(
      zeni.server.data.spaces.where(
        (space) => space['id'] != DemoHousehold.meSpace,
      ),
      hasLength(1),
    );
  });
}
