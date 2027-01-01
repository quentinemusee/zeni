import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Several currencies, without conversion: Camille has euros in Lyon and
/// francs in Geneva.
void main() {
  setUpAll(loadPhoneFonts);

  const search = 'Lidl, > 50 €, November…';

  FakeSupabase swiss() => FakeSupabase()..data.addSwissAccount();

  Row spaceOf(ZeniTester zeni, String id) =>
      zeni.server.data.spaces.firstWhere((row) => row['id'] == id);

  testWidgets('the main currency comes first, and nothing is added to it', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    // The ring is the one of the euros, as without the francs.
    await zeni.see('€1,397.36');
    await zeni.see('€1,438.40 spent of €1,900');
    await zeni.see('CHF2,450.00');

    // What is available, one currency after the other, and what the ring
    // leaves out.
    await zeni.tap('Available');
    await zeni.see('Where does this amount come from?');
    await zeni.see('CHF2,390.00');
    await zeni.see(
      'Not counted in the budgets: CHF165.00 spent in another currency.',
    );
    await zeni.back();

    // One total per currency.
    await zeni.openTab('Accounts');
    await zeni.see('€16,077.20');
    await zeni.see('CHF2,450.00');
    zeni.dontSee('€18,527.20');

    await zeni.openTab('Budget');
    await zeni.see('€1,438.40 of €1,900');
    await zeni.see('CHF165');
    await zeni.see(
      'Not counted in the budgets: CHF165.00 spent in another currency.',
    );
  });

  testWidgets('the months are told in one currency, and then in another', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Budget');
    await zeni.tap('A month costs you €1,587');
    await zeni.see('Month after month');
    await zeni.tap('CHF');
    await zeni.see('A month costs you CHF225');
    zeni.dontSee('A month costs you €1,587');
    await zeni.back();

    // How a month went follows, and its limits stay those of the euros.
    await zeni.see('A month costs you CHF225');
    await zeni.tapIcon('Previous month');
    await zeni.see('You kept CHF575');
    zeni.dontSee(RegExp('limits exceeded'));
    await zeni.tap('EUR');
    await zeni.see(RegExp(r'^You kept €82[01](\.\d\d)?$'));
    await zeni.see('3 limits exceeded out of 5');
  });

  testWidgets('a category is told in the currency of the months', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Budget');
    await zeni.tap('A month costs you €1,587');
    await zeni.tap('CHF');
    await zeni.tap('Food');
    // A budget would only count the euros: none is offered here.
    await zeni.see('CHF120.00');
    await zeni.see('Migros Geneve');
    zeni.dontSee('Set a limit');
  });

  testWidgets('the list of transactions totals each currency', (tester) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Transactions');
    await zeni.see(RegExp(r'^Out CHF165\.00$'));
    await zeni.see(RegExp(r'^In CHF800\.00$'));
  });

  testWidgets('the bars of the months tell what they leave out', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Transactions');
    await zeni.see(RegExp(r'^Bars in EUR\. Not counted: CHF[\d,.]+\.$'));
    await zeni.type(search, 'migros');
    // Only francs: the bars are in francs, and leave nothing out.
    await zeni.see('Migros Geneve');
    zeni.dontSee(RegExp('^Bars in'));
  });

  testWidgets('the bars are in the currency in which something moved', (
    tester,
  ) async {
    final server = swiss();
    for (final (account, cents, category) in [
      (DemoHousehold.checking, -10000, 'transfer'),
      (DemoHousehold.swiss, 90000, 'income'),
    ]) {
      for (final month in [11, 12]) {
        server.data.addTransaction(
          'quartz-$account-$month',
          account,
          DateTime(2026, month, 2),
          'VIR QUARTZ',
          cents,
          category,
          pairId: category == 'transfer' ? 'pair-$month' : null,
        );
      }
    }
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Transactions');
    await zeni.type(search, 'quartz');
    // The transfers in euros count for nothing: the income is compared.
    await zeni.scrollTo(
      find.bySemanticsLabel(RegExp(r'^November.*, In CHF900\.00$')),
    );
    zeni.dontSee(RegExp('^Bars in'));
  });

  testWidgets('an amount is looked for in the currency typed', (tester) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Transactions');
    await zeni.type(search, '120,00');
    await zeni.see('120.00');
    await zeni.see('Migros Geneve');
    await zeni.type(search, '120 €');
    await zeni.see('€120.00');
    zeni.dontSee('Migros Geneve');
    await zeni.type(search, '120 chf');
    await zeni.see('CHF120.00');
    await zeni.see('Migros Geneve');
  });

  testWidgets('a yearly expense starts from a payment in its currency', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Budget');
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Anticipate a yearly expense');
    await zeni.tap('Choose a past payment (optional)');
    await zeni.see(
      'Only payments in EUR, the currency of the yearly expenses.',
    );
    await zeni.type('Search a payment', 'migros');
    await zeni.see('No payment found');
    zeni.dontSee('Migros Geneve');
  });

  testWidgets('a personal space changes its main currency at once', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Automatic: EUR');
    await zeni.tap('Main currency');
    await zeni.see('The currency of most of the current accounts');
    await zeni.tap('CHF');
    await zeni.see(
      RegExp('^Budgets, the goal of the month and yearly expenses'),
    );
    await zeni.tap('Change the currency');
    zeni.dontSee('Automatic: EUR');
    expect(
      spaceOf(zeni, DemoHousehold.meSpace),
      containsPair('main_currency', 'CHF'),
    );
    await zeni.back();

    // The ring is the one of the francs; the limits kept their amounts.
    await zeni.see('CHF165 spent of CHF1,900');
    await zeni.openTab('Budget');
    await zeni.see('CHF165 of CHF1,900');
    await zeni.see(
      'Not counted in the budgets: €1,438.40 spent in another currency.',
    );

    // Back to the currency of most accounts.
    await zeni.openTab('Home');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Main currency');
    await zeni.tap('Automatic');
    await zeni.tap('Change the currency');
    await zeni.see('Automatic: EUR');
  });

  testWidgets('a group agrees on its main currency', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Maison');
    await zeni.tap('Shared space');
    await zeni.see('Automatic: EUR');
    await zeni.tap('Main currency');
    await zeni.tap('CHF');
    await zeni.tap('Change the currency');
    await zeni.see('Sent to the other members for agreement');
    await zeni.see('Main currency: CHF');
    await zeni.see('Automatic: EUR');
    expect(
      spaceOf(zeni, DemoHousehold.homeSpace),
      containsPair('main_currency', 'EUR'),
    );

    zeni.server.answerAsAlex(accept: true);
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    zeni.dontSee('Automatic: EUR');
    expect(
      spaceOf(zeni, DemoHousehold.homeSpace),
      allOf(
        containsPair('main_currency', 'CHF'),
        containsPair('main_currency_chosen', true),
      ),
    );
  });

  testWidgets('an account kept by hand has the currency chosen for it', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Accounts');
    await zeni.tapIcon('Add');
    await zeni.tap('Manual account');
    await zeni.type('Name', 'Coffre à Genève');
    await zeni.tap('EUR');
    await zeni.tap('CHF');
    await zeni.type('Balance', '300');
    await zeni.tap('Save');
    await zeni.see('Coffre à Genève');
    await zeni.see('CHF300.00');
    expect(zeni.server.data.accounts.last, containsPair('currency', 'CHF'));
    // The euros are still the total that comes first.
    await zeni.see('€16,077.20');
  });

  testWidgets('a transfer between two currencies is marked by hand', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Transactions');
    await zeni.tap('Migros Geneve');
    await zeni.tap('Category');
    await zeni.tap('Internal transfer');
    await zeni.tap('This one only');
    await zeni.back();
    await zeni.openTab('Budget');
    await zeni.see(
      'Not counted in the budgets: CHF45.00 spent in another currency.',
    );
  });

  testWidgets('an older server knows no main currency', (tester) async {
    final server = swiss()
      ..missing.addAll(const [
        FakeSupabase.mainCurrency,
        'set_space_currency',
        'uncounted_spending',
      ]);
    final zeni = await ZeniTester.start(tester, server: server);
    // As before: the euros first.
    await zeni.see('€1,438.40 spent of €1,900');
    zeni.dontSee("Your data couldn't be refreshed");
    await zeni.openTab('Budget');
    await zeni.see('€1,438.40 of €1,900');
    await zeni.see('CHF165');
    zeni.dontSee(RegExp('^Not counted'));
    await zeni.openTab('Home');
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Budget month starts on');
    zeni.dontSee('Main currency');
  });

  testWidgets('the net worth is converted for who asks for it', (tester) async {
    final zeni = await ZeniTester.start(tester, server: swiss());
    await zeni.openTab('Accounts');
    await zeni.see('Total in EUR');
    zeni.dontSee(RegExp('≈'));
    await zeni.tap('Total in EUR');
    // 2,450 francs at 0.921 for a euro, on top of the euros.
    await zeni.see('≈ €18,737.35');
    await zeni.see(RegExp(r'^European Central Bank rates of \w+ \d+, 2026$'));
    zeni.dontSee(RegExp('^Not counted'));
    // Each currency keeps its own total.
    await zeni.see('€16,077.20');
    await zeni.see('CHF2,450.00');

    // The choice stays, and needs no network.
    await zeni.relaunch();
    await zeni.loseNetwork();
    await zeni.openTab('Accounts');
    await zeni.see('≈ €18,737.35');
    await zeni.tap('Total in EUR');
    zeni.dontSee(RegExp('≈'));
  });

  testWidgets('a currency without a rate is told, not counted', (tester) async {
    final server = swiss();
    server.data.accounts.add({
      ...server.data.accounts.firstWhere(
        (row) => row['id'] == DemoHousehold.swiss,
      ),
      'id': 'acc-pesos',
      'name': 'Buenos Aires',
      'currency': 'ARS',
    });
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Accounts');
    await zeni.tap('Total in EUR');
    await zeni.see('≈ €18,737.35');
    await zeni.see('Not counted, no rate available: ARS');
  });

  testWidgets('nothing is offered without something to convert', (
    tester,
  ) async {
    for (final server in [
      FakeSupabase(),
      swiss()..data.exchangeRates.clear(),
      swiss()..missing.add('v_converted_net_worth'),
    ]) {
      final zeni = await ZeniTester.start(tester, server: server);
      await zeni.openTab('Accounts');
      await zeni.see('€16,077.20');
      zeni
        ..dontSee(RegExp('^Total in'))
        ..dontSee("Your data couldn't be refreshed");
      await tester.pumpWidget(const SizedBox());
    }
  });
}
