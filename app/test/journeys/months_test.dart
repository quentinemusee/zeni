import 'package:flutter/widgets.dart' show Offset, Text;
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/budgets/presentation/months_page.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// The months side by side: what one costs, and where it goes.
void main() {
  setUpAll(loadPhoneFonts);

  const headline = 'A month costs you €1,587';
  final cost = RegExp('^A month costs you');

  /// The page, opened from the budgets.
  Future<ZeniTester> months(WidgetTester tester, {FakeSupabase? server}) async {
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Budget');
    await zeni.tap(cost);
    await zeni.see('Month after month');
    return zeni;
  }

  /// Every text of the page that is built.
  List<String?> told(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(of: find.byType(MonthsPage), matching: find.byType(Text)),
    ))
      text.data,
  ];

  /// Takes out the transactions that [wanted] picks.
  void remove(DemoHousehold data, bool Function(Row row) wanted) {
    final gone = {for (final row in data.transactions.where(wanted)) row['id']};
    data
      ..transactions.removeWhere((row) => gone.contains(row['id']))
      ..splits.removeWhere((row) => gone.contains(row['transaction_id']))
      ..contributions.removeWhere(
        (row) => gone.contains(row['transaction_id']),
      );
  }

  testWidgets('the budgets tell what a month costs, and open the page', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.see(headline);
    await zeni.see(
      'The last three months: €160.17 less a month than the three before',
    );
    // A month that is over tells it too.
    await zeni.tapIcon('Previous month');
    await zeni.tap(headline);

    await zeni.see('Month after month');
    await zeni.see(headline);
    await zeni.see(
      RegExp(r'^€91[67](\.\d\d)? left each month · 12 months out of 12$'),
    );
    await zeni.see('Average of 12 months: €1,587');
    await zeni.see('What changed');
    await zeni.see('€77.07 a month, against €252.28 on the three before');
    await zeni.see('Where the money goes');
    await zeni.see('€907.19 a month on average');
    await zeni.see('57%');
    // A year is known: nothing to say about the history.
    zeni.dontSee(RegExp('^Your accounts are known since'));
    await zeni.back();
    await zeni.see('November');
  });

  testWidgets('a figure becomes the subject of the page', (tester) async {
    final zeni = await months(tester);
    await zeni.tap('Income');
    await zeni.see('€2,504.17 comes in each month');
    await zeni.see(
      RegExp(
        r'^The last three months: €21[67](\.\d\d)? less a month than the '
        r'three before$',
      ),
    );
    await zeni.see('Average of 12 months: €2,504.17');
    await zeni.see('November · €2,450');
    // The categories only tell about the spending.
    zeni.dontSee('What changed');
    await zeni.see('Where the money goes');

    await zeni.tap('Saved');
    await zeni.see('You put €200 aside each month');
    await zeni.see('The last three months: as the three before');
    await zeni.tap('Spent');
    await zeni.see(headline);
    await zeni.see('What changed');
  });

  testWidgets('a bar tells its month, and opens it in the budgets', (
    tester,
  ) async {
    final zeni = await months(tester);
    // The last month that is over, until another one is chosen.
    await zeni.see('November · €1,629.12');
    await zeni.tap('Dec');
    await zeni.see('December, so far · €1,438.40');
    await zeni.tap('Oct');
    await zeni.tap(RegExp('^October · €'));
    await zeni.see('October');
    await zeni.see(RegExp(r'^You kept €\d'));
    zeni.dontSee('Month after month');
    // The page is still one tap away.
    await zeni.tap(cost);
    await zeni.see('Month after month');
  });

  testWidgets('a category opens what it is made of', (tester) async {
    final zeni = await months(tester);
    await zeni.tap('Leisure');
    await zeni.see('The last months');
    await zeni.back();
    await zeni.see('Month after month');
    await zeni.tap('Housing');
    await zeni.see('The last months');
  });

  testWidgets('the page asks the server again when pulled', (tester) async {
    final zeni = await months(tester);
    int asked() =>
        zeni.server.calls.where((call) => call == 'month_summaries').length;
    final before = asked();
    zeni.server.data.addTransaction(
      'pulled',
      DemoHousehold.checking,
      DateTime(2026, 11, 20),
      'CB LE LOUVRE',
      -120000,
      'leisure',
    );
    await zeni.drag(find.text(headline), const Offset(0, 400));
    expect(asked(), before + 1);
    await zeni.see('A month costs you €1,687');
  });

  testWidgets('it shows without a connection', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    await zeni.relaunch();
    await zeni.openTab('Budget');
    await zeni.tap(headline);
    await zeni.see(
      RegExp(r'^€91[67](\.\d\d)? left each month · 12 months out of 12$'),
    );
    await zeni.tap('Oct');
    await zeni.see(RegExp('^October · €'));
  });

  testWidgets('an older server gives the same figures, month by month', (
    tester,
  ) async {
    final zeni = await months(tester);
    final figures = told(tester);
    expect(zeni.server.calls, contains('month_summaries'));
    await zeni.relaunch();

    final older = FakeSupabase()..missing.add('month_summaries');
    final other = await months(tester, server: older);
    expect(told(tester), figures);
    expect(
      other.server.calls.where((call) => call == 'month_summary').length,
      greaterThanOrEqualTo(25),
    );
  });

  testWidgets('a group has its own', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tap('A month costs you €418.80');
    await zeni.see(
      RegExp(r'^€58[01](\.\d\d)? left each month · 9 months out of 9$'),
    );
    await zeni.see('Average of 9 months: €418.80');
    // Less than a year is known: the file of the bank has the rest.
    await zeni.see('Your accounts are known since February');
    await zeni.tap('Import a file');
    await zeni.see('Choose a file');
  });

  testWidgets('too few months tell nothing yet', (tester) async {
    final server = FakeSupabase();
    remove(
      server.data,
      (row) => '${row['booked_at']}'.compareTo('2026-10-01') < 0,
    );
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.openTab('Budget');
    await zeni.see('By category');
    zeni.dontSee(cost);
    // Another app may still lead there.
    await zeni.openLink('/budgets/months');
    await zeni.see('Not enough months yet');
    await zeni.see(
      'It takes three whole months to tell what one costs, and your accounts '
      'are known since October.',
    );
    zeni.dontSee(cost);
  });

  /// The online account is new: all that is known of it is an expense of
  /// [cents] in November.
  FakeSupabase withNewAccount(int cents) {
    final server = FakeSupabase();
    remove(server.data, (row) => row['account_id'] == DemoHousehold.online);
    server.data.addTransaction(
      'new-account',
      DemoHousehold.online,
      DateTime(2026, 11, 12),
      'CB NOUVEAU COMPTE',
      -cents,
      'groceries',
    );
    return server;
  }

  testWidgets('a new account in use is said to be waited for', (tester) async {
    final zeni = await ZeniTester.start(tester, server: withNewAccount(90000));
    await zeni.openTab('Budget');
    zeni.dontSee(cost);
    final waits = RegExp('is known since November: the months can be');
    await zeni.see(waits);
    await zeni.tap('Month after month');
    await zeni.see('Not enough months yet');
    await zeni.see(waits);
  });

  testWidgets('a new account that hardly pays changes nothing', (tester) async {
    final zeni = await ZeniTester.start(tester, server: withNewAccount(300));
    await zeni.openTab('Budget');
    await zeni.see(cost);
    zeni.dontSee(RegExp('is known since'));
  });

  testWidgets('hidden amounts stay hidden', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Hide the amounts');
    await zeni.openTab('Budget');
    await zeni.tap(cost);
    await zeni.see('Month after month');
    zeni.dontSee(RegExp(r'€\d'));
  });
}
