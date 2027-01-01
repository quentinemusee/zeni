import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/transactions/presentation/quick_sort_controller.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// A month is over: how it went, and what it was made of.
void main() {
  setUpAll(loadPhoneFonts);

  /// The phone on a [day] of January 2027.
  Future<ZeniTester> inJanuary(
    WidgetTester tester, {
    int day = 2,
    void Function(DemoHousehold data)? change,
  }) {
    final server = FakeSupabase(today: DateTime(2027, 1, day));
    change?.call(server.data);
    return ZeniTester.start(tester, server: server);
  }

  /// The budgets of November, on the 16th of December, after a [change] of
  /// what happened; those of the group when [together].
  Future<ZeniTester> november(
    WidgetTester tester, {
    void Function(DemoHousehold data)? change,
    bool together = false,
  }) async {
    final server = FakeSupabase();
    change?.call(server.data);
    final zeni = await ZeniTester.start(tester, server: server);
    if (together) await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    return zeni;
  }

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

  /// What the transactions listed on the page add up to, in cents.
  int listed(WidgetTester tester) => tester
      .widgetList<TransactionTile>(find.byType(TransactionTile))
      .fold(
        0,
        (sum, tile) => sum + (tile.part ?? tile.transaction.amount).cents,
      );

  testWidgets('it waits on the home page until it is seen', (tester) async {
    final zeni = await inJanuary(tester);
    await zeni.see('December is over');
    await zeni.tap('See how the month went');
    await zeni.see('December 2026');
    await zeni.see(RegExp(r'^You kept €[\d,.]+$'));

    await zeni.openTab('Home');
    zeni.dontSee('December is over');
    // The current month is one tap away.
    await zeni.openTab('Budget');
    await zeni.tap('December 2026');
    await zeni.see('January');
    zeni.dontSee(RegExp('^You kept'));
    await zeni.relaunch();
    zeni.dontSee('December is over');

    // Each space tells its own.
    await zeni.tap('Maison');
    await zeni.see('December is over');
  });

  testWidgets('who goes there alone has seen it too', (tester) async {
    final zeni = await inJanuary(tester);
    await zeni.openTab('Budget');
    await zeni.see('January');
    await zeni.openTab('Home');
    await zeni.see('December is over');
    await zeni.openTab('Budget');
    await zeni.tapIcon('Previous month');
    await zeni.see(RegExp('^You kept'));
    await zeni.openTab('Home');
    zeni.dontSee('December is over');
  });

  testWidgets('after a week it is old news', (tester) async {
    final zeni = await inJanuary(tester, day: 7);
    await zeni.see('December is over');
    await zeni.leaveFor(const Duration(days: 1));
    zeni.dontSee('December is over');
  });

  testWidgets('who does not want to know is left alone', (tester) async {
    final zeni = await inJanuary(tester);
    await zeni.see('December is over');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Alerts');
    await zeni.tap('A month is over');
    await zeni.back();
    await zeni.back();
    zeni.dontSee('December is over');
  });

  testWidgets('a server that does not tell it yet changes nothing else', (
    tester,
  ) async {
    final zeni = await inJanuary(
      tester,
      change: (data) =>
          data.notificationSettings.single.remove('monthly_summaries'),
    );
    await zeni.see('December is over');
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Alerts');
    await zeni.see('A subscription starts');
    zeni.dontSee('A month is over');
  });

  testWidgets('a month without anything has nothing to tell', (tester) async {
    final zeni = await inJanuary(
      tester,
      change: (data) =>
          remove(data, (row) => '${row['booked_at']}'.startsWith('2026-12')),
    );
    zeni.dontSee('December is over');
    await zeni.openTab('Budget');
    await zeni.tapIcon('Previous month');
    await zeni.see('December 2026');
    zeni.dontSee(RegExp('^You (kept|spent)'));
    // The rest of the page is still there.
    await zeni.see('By category');
  });

  testWidgets('its notification opens it, in its space', (tester) async {
    final zeni = await inJanuary(
      tester,
      change: (data) => data.notifications.add({
        ...data.notifications.first,
        'id': 'month-of-home',
        'kind': 'month_ended',
        'space_id': DemoHousehold.homeSpace,
        'payload': <String, Object?>{
          'month': '2026-12-01',
          'currency': 'EUR',
          'income_cents': 100000,
          'spent_cents': 38283,
        },
        'read_at': null,
      }),
    );
    zeni.pushes.tap('month-of-home');
    await zeni.settle();
    await zeni.see('December 2026');
    await zeni.see(RegExp('^You kept'));
    // The home tab still has the notifications.
    await zeni.openTab('Home');
    await zeni.back();
    // The group is the one shown, and has been seen.
    zeni.dontSee('December is over');
    await zeni.tap('Personal');
    await zeni.see('December is over');
  });

  testWidgets('what changed opens what it is made of', (tester) async {
    final zeni = await november(tester);
    await zeni.see('What changed');
    await zeni.see('Average of the 3 months before');
    await zeni.see('€49.91 more');
    await zeni.tap('€67.68, against €17.77 on average');

    // The page of the category says the same.
    await zeni.see('Culture');
    await zeni.see('€18 a month on average');
    final spent = -listed(tester);
    expect(spent, inInclusiveRange(67_50, 68_49));
    await zeni.see('€${(spent / 100).toStringAsFixed(2)}');

    // From there, a limit is a few taps away.
    await zeni.tap('Set a limit');
    await zeni.see('Culture');
    await zeni.type('Monthly limit', '40');
    await zeni.tap('Save');
    expect(
      zeni.server.limitOf(
        DemoHousehold.meSpace,
        DemoHousehold.category(DemoHousehold.meSpace, 'culture'),
      ),
      4000,
    );
    // It starts now, and shows where one was.
    await zeni.see('December');
    await zeni.see('€40.00 left');
    await zeni.tapIcon('Previous month');
    await zeni.see('This budget did not exist that month.');
  });

  testWidgets('a month is compared with whole ones only', (tester) async {
    // The bank gives what it knows since the 10th of September.
    final zeni = await november(
      tester,
      change: (data) => remove(
        data,
        (row) => '${row['booked_at']}'.compareTo('2026-09-10') < 0,
      ),
    );
    await zeni.see(
      RegExp(r'^Spending: (€[\d,.]+ (more|less) than|as) in October$'),
    );
    await zeni.see('October');
    await zeni.tapOn(
      find.textContaining(RegExp(r'^€[\d,.]+, against €[\d,.]+ in October')),
    );
    await zeni.see(RegExp(r'^€[\d,.]+ in October$'));

    // October has nothing to be compared with.
    await zeni.back();
    await zeni.tapIcon('Previous month');
    await zeni.see(RegExp('^You kept'));
    zeni
      ..dontSee(RegExp('^Spending:'))
      ..dontSee('What changed');
  });

  testWidgets('what is unlike the rest is pointed at', (tester) async {
    final zeni = await november(
      tester,
      change: (data) => data.addTransaction(
        'washing-machine',
        DemoHousehold.checking,
        DateTime(2026, 11, 19),
        'CB DARTY LYON',
        -64900,
        'electronics',
        counterparty: 'Darty',
      ),
    );
    await zeni.see(RegExp(r'^Spending: €[\d,.]+ more than usual$'));
    await zeni.see('Unusual expenses');
    await zeni.tap('Darty');
    await zeni.see('Electronics');
  });

  testWidgets('a deficit is said as it is', (tester) async {
    final zeni = await november(
      tester,
      change: (data) => data.addTransaction(
        'roof',
        DemoHousehold.checking,
        DateTime(2026, 11, 19),
        'CB TOITURES DU RHONE',
        -200000,
        'home_maintenance',
      ),
    );
    await zeni.see(
      RegExp(r'^You spent €1,\d{3}(\.\d\d)? more than you received$'),
    );
  });

  testWidgets('without income, only what was spent matters', (tester) async {
    final zeni = await november(
      tester,
      together: true,
      change: (data) => remove(
        data,
        (row) =>
            row['account_id'] == DemoHousehold.joint &&
            (row['amount_cents']! as int) > 0,
      ),
    );
    await zeni.see(RegExp(r'^You spent €[\d,.]+ together$'));
    await zeni.see('Your limit held');
  });

  testWidgets('what is still to sort is sorted from there', (tester) async {
    final zeni = await november(
      tester,
      change: (data) {
        for (final row in data.transactions) {
          if (row['id'] == '2026-11-10-prlv-sepa-salle-du-parc') {
            final unsorted = DemoHousehold.category(
              DemoHousehold.meSpace,
              'uncategorized',
            );
            row['category_id'] = unsorted;
            data.splits.singleWhere(
              (split) => split['transaction_id'] == row['id'],
            )['category_id'] = unsorted;
          }
        }
      },
    );
    await zeni.see('1 transaction to sort');
    await zeni.tap('Sort them for a truer picture');
    // Those of December wait for their turn.
    await zeni.see('0 of 1');
    await zeni.see('Salle du Parc');
    await zeni.tap('Another category');
    await zeni.tap('Sport');
    await zeni.see('All sorted!');
    await zeni.tap('Done');
    await zeni.wait(QuickSort.patience);
    await zeni.see('November');
    await zeni.see(RegExp('^You kept'));
    zeni.dontSee('Sort them for a truer picture');
    await zeni.openTab('Home');
    await zeni.see('8 transactions to sort');
  });

  testWidgets('hidden amounts stay hidden', (tester) async {
    final zeni = await inJanuary(tester);
    await zeni.tapIcon('Hide the amounts');
    await zeni.tap('December is over');
    await zeni.see(RegExp('^You kept'));
    await zeni.see('What changed');
    zeni.dontSee(RegExp(r'€\d'));
  });
}
