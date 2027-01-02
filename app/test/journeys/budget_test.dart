import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/zeni_tester.dart';

/// Giving the month a direction, and seeing how it goes.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> open(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    return zeni;
  }

  /// What the server limits [key] to this month, in cents.
  int? limitOf(ZeniTester zeni, String key) => zeni.server.limitOf(
    DemoHousehold.meSpace,
    DemoHousehold.category(DemoHousehold.meSpace, key),
  );

  testWidgets('a limit is created, with an idea of the amount', (tester) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Add a goal');
    await zeni.see('What do you want to do?');
    await zeni.tap('Limit a spending');
    await zeni.tap('What to limit?');
    // What is limited already tells it.
    await zeni.see('€360');
    await zeni.tap('Health');
    await zeni.tap(RegExp(r'^About €\d+ a month lately$'));
    await zeni.tap('Save');

    // Back on the budgets, with the new one.
    await zeni.see('By category');
    await zeni.see('Health');
    expect(limitOf(zeni, 'health'), greaterThan(0));
  });

  testWidgets('limiting again what is limited starts from its limit', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Limit a spending');
    await zeni.tap('What to limit?');
    await zeni.tap('Groceries');
    await zeni.see('360.00');
    await zeni.type('Monthly limit', '400');
    await zeni.tap('Save');
    // What the months before carried over stays: the switch was on.
    await zeni.see(RegExp('of €396'));
    expect(limitOf(zeni, 'groceries'), 40000);
  });

  testWidgets('a limit moves to another category', (tester) async {
    final zeni = await open(tester);
    final before = limitOf(zeni, 'restaurants');
    await zeni.tap('Restaurants');
    await zeni.tapIcon('Edit the budget');
    await zeni.tap('Restaurants');
    await zeni.tap('Health');
    await zeni.tap('Save');
    expect(limitOf(zeni, 'health'), before);
    expect(limitOf(zeni, 'restaurants'), isNull);
  });

  testWidgets('a limit asks for a real amount', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Restaurants');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '0');
    await zeni.tap('Save');
    await zeni.see('Enter an amount greater than zero.');
  });

  testWidgets('a limit is changed, then removed with its page', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Restaurants');
    await zeni.see('€4.89 over');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '100');
    await zeni.tap('Save');
    await zeni.see('€35.11 left');

    await zeni.tapIcon('Edit the budget');
    await zeni.tapIcon('Delete');
    await zeni.see('Stop this budget? Past months keep it.');
    await zeni.tap('Delete');
    // Neither the form nor the page of the budget stays.
    await zeni.see('By category');
    zeni.dontSee('Restaurants');
    expect(limitOf(zeni, 'restaurants'), isNull);

    // The months before keep it, and its page.
    await zeni.tapIcon('Previous month');
    await zeni.tap('Restaurants');
    expect(find.byTooltip('Edit the budget'), findsNothing);
    await zeni.tapIcon('Previous month');
    await zeni.see('October');
    await zeni.see('Restaurants');
  });

  testWidgets('a change made from a past month shows in the current one', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    await zeni.tap('Restaurants');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '100');
    await zeni.tap('Save');
    await zeni.see('December');
    await zeni.see('€35.11 left');
  });

  testWidgets('the operations behind a limit are on its page', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Restaurants');
    await zeni.see('The last months');
    await zeni.see('Transactions');
    final tiles = tester.widgetList<TransactionTile>(
      find.byType(TransactionTile),
    );
    expect(tiles, isNotEmpty);
    expect(
      tiles.fold(0, (sum, tile) => sum + tile.transaction.amount.cents),
      -6489,
    );
    // The month before, then a month without this budget.
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    for (var i = 0; i < 4; i++) {
      await zeni.tapIcon('Previous month');
    }
    await zeni.see('This budget did not exist that month.');
    await zeni.see('Restaurants');
    // One tap comes back.
    await zeni.tap('July');
    await zeni.see('December');
  });

  testWidgets('each space opens on its current month', (tester) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    await zeni.openTab('Home');
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.see('December');
  });

  testWidgets('a monthly saving is set, changed and removed', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Monthly savings');
    await zeni.tapIcon('Delete');
    await zeni.see('Delete the monthly savings goal?');
    await zeni.tap('Delete');
    await zeni.see('Goals');
    zeni.dontSee('Monthly savings');

    await zeni.tapIcon('Add a goal');
    await zeni.tap('Save every month');
    await zeni.type('Amount to put aside each month', '180');
    await zeni.tap('Save');
    await zeni.see('By category');
    await zeni.see('€200 of €180');

    await zeni.tap('Monthly savings');
    await zeni.type('Amount to put aside each month', '400');
    await zeni.tap('Save');
    await zeni.see('€200 of €400');
  });

  testWidgets('a project is prepared, followed and dropped', (tester) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Prepare a project');
    await zeni.type('Name', 'Cargo bike');
    await zeni.type('Target amount', '2400');
    await zeni.tap('Choose a date');
    await zeni.tap('OK');
    await zeni.type('Amount put aside', '400');
    await zeni.tap('Save');
    await zeni.see('Cargo bike');
    await zeni.see('€400 of €2,400');

    await zeni.tap('Cargo bike');
    await zeni.type('Amount put aside', '2400');
    await zeni.tap('Save');
    await zeni.see(RegExp('Reached'));

    await zeni.tap('Cargo bike');
    await zeni.tapIcon('Delete');
    await zeni.see('Delete Cargo bike?');
    await zeni.tap('Delete');
    await zeni.see('Goals');
    zeni.dontSee('Cargo bike');
  });

  testWidgets('a yearly expense starts from a past payment', (tester) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Anticipate a yearly expense');
    await zeni.tap('Choose a past payment (optional)');
    await zeni.tap('MAIF Assurances');
    // Its name, amount and date are known.
    await zeni.see('42.30');
    await zeni.tap('Save');
    await zeni.see('Yearly expenses');
    await zeni.see('MAIF Assurances');
    expect(zeni.server.data.provisions.last['amount_cents'], 4230);

    await zeni.tap('MAIF Assurances');
    await zeni.type('Name', 'Home insurance');
    await zeni.tap('Save');
    await zeni.see('Home insurance');

    await zeni.tap('Home insurance');
    await zeni.tapIcon('Delete');
    await zeni.tap('Delete');
    await zeni.see('Yearly expenses');
    zeni.dontSee('Home insurance');
  });

  testWidgets('what was spent opens its operations', (tester) async {
    final zeni = await open(tester);
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    await zeni.tap('Spent');
    // The operations of that month, on their own tab.
    await zeni.see('November');
    await zeni.see(RegExp(r'^\d+ transactions$'));
    expect(
      tester
          .widgetList<TransactionTile>(find.byType(TransactionTile))
          .every((tile) => tile.transaction.amount.isNegative),
      isTrue,
    );
  });

  testWidgets('a month that cannot be fetched can be asked again', (
    tester,
  ) async {
    final zeni = await open(tester);
    zeni.server.offline = true;
    await zeni.tapIcon('Previous month');
    await zeni.see('No connection. Check your network and try again.');
    zeni.server.offline = false;
    await zeni.tap('Retry');
    await zeni.see('By category');
    await zeni.see('November');
  });

  testWidgets('what is available tells what it is made of', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap(RegExp('^Available'));
    await zeni.see('Where does this amount come from?');
    await zeni.tap(RegExp('^Set aside'));
    await zeni.see('Regular payments');
  });

  testWidgets('a refused change says so and leaves the form open', (
    tester,
  ) async {
    final zeni = await open(tester);
    zeni.server.failures['set_budget'] = const FakePostgrestError.forbidden();
    await zeni.tap('Restaurants');
    await zeni.tapIcon('Edit the budget');
    await zeni.type('Monthly limit', '100');
    await zeni.tap('Save');
    await zeni.see('Your session has expired. Please sign in again.');
    await zeni.see('Monthly limit');
  });
}
