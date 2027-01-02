import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/quick_sort_controller.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Sorting, a card at a time, what the app could not sort by itself.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> open(WidgetTester tester, {FakeSupabase? server}) async {
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tap('8 transactions to sort');
    await zeni.see('0 of 8');
    return zeni;
  }

  /// Puts the card shown in the category called [name].
  Future<void> put(ZeniTester zeni, String name) async {
    await zeni.tap('Another category');
    await zeni.tap(name);
  }

  /// The categories, on the server, of the transactions whose label contains
  /// [label].
  Set<String> stored(ZeniTester zeni, String label) => {
    for (final row in zeni.server.data.transactions)
      if ('${row['raw_label']}'.contains(label))
        '${row['category_id']}'.split('/').last,
  };

  testWidgets('everything is sorted in a few taps', (tester) async {
    final zeni = await open(tester);
    // The three coffees read the same: one card for all of them.
    await zeni.see('Le Comptoir');
    await zeni.see(RegExp('3 identical transactions'));
    await put(zeni, 'Restaurants');
    await zeni.see('3 of 8');
    await zeni.see('Le Comptoir: Restaurants');

    // Then the largest amounts first.
    await zeni.see('Carrefour Drive Ecully');
    await put(zeni, 'Groceries');
    await zeni.see('Decathlon Bron');
    await put(zeni, 'Sport');
    await zeni.see('Léa Bernard');
    await put(zeni, 'Income');
    await zeni.see('Helloasso');
    await put(zeni, 'Gifts');
    await zeni.see('Marche ST Antoine');
    await put(zeni, 'Groceries');

    await zeni.see('All sorted!');
    await zeni.see(RegExp('^8 transactions sorted'));
    await zeni.tap('Done');
    await zeni.wait(QuickSort.patience);
    expect(stored(zeni, 'LE COMPTOIR'), {'restaurants'});
    expect(stored(zeni, 'DECATHLON'), {'sport'});
    expect(stored(zeni, 'CARREFOUR DRIVE'), {'groceries'});
    expect(stored(zeni, 'HELLOASSO'), {'gifts'});
    expect(stored(zeni, 'LEA BERNARD'), {'income'});
    expect(stored(zeni, 'MARCHE'), {'groceries'});
    // Nothing is left to do about it on the home screen.
    await zeni.see('To do');
    zeni.dontSee(RegExp('to sort'));
  });

  testWidgets('a suggestion is one tap away', (tester) async {
    final zeni = await open(tester);
    // The supermarket is known already from its other shops.
    await zeni.tap('Later');
    await zeni.see('Carrefour Drive Ecully');
    await zeni.tap('Groceries');
    await zeni.see('Carrefour Drive Ecully: Groceries');
    await zeni.wait(QuickSort.patience);
    expect(stored(zeni, 'CARREFOUR DRIVE'), {'groceries'});
  });

  testWidgets(
    'a second tap does not sort the next card, that nobody has read',
    (tester) async {
      final zeni = await open(tester);
      // The suggestions stay at the same place from a card to the next.
      final suggestion = tester.getCenter(find.byType(CategoryAvatar).first);
      await tester.tapAt(suggestion);
      await tester.tapAt(suggestion);
      await zeni.turn(const Duration(milliseconds: 100));
      await zeni.turn(const Duration(milliseconds: 100));
      await tester.tapAt(suggestion);
      await zeni.settle();
      await zeni.see('3 of 8');
      await zeni.see('Carrefour Drive Ecully');

      await tester.tapAt(suggestion);
      await zeni.settle();
      await zeni.see('4 of 8');
    },
  );

  testWidgets('a decision taken back was never sent', (tester) async {
    final zeni = await open(tester);
    zeni.server.calls.clear();
    await put(zeni, 'Gifts');
    await zeni.tap('Undo');
    await zeni.see('Le Comptoir');
    await zeni.see('0 of 8');
    await zeni.wait(QuickSort.patience * 2);
    expect(zeni.server.calls, isEmpty);
    expect(stored(zeni, 'LE COMPTOIR'), {'uncategorized'});
  });

  testWidgets('closing the page keeps the last decision', (tester) async {
    final zeni = await open(tester);
    await put(zeni, 'Restaurants');
    await zeni.back();
    await zeni.see('5 transactions to sort');
    expect(stored(zeni, 'LE COMPTOIR'), {'restaurants'});
  });

  testWidgets('leaving the app keeps the last decision', (tester) async {
    final zeni = await open(tester);
    await put(zeni, 'Restaurants');
    await zeni.leaveFor(const Duration(seconds: 1));
    expect(stored(zeni, 'LE COMPTOIR'), {'restaurants'});
    // What is done is done.
    zeni.dontSee('Undo');
    await zeni.see('Carrefour Drive Ecully');
  });

  testWidgets('a decision that cannot be saved comes back at the end', (
    tester,
  ) async {
    // A server that takes nothing late is asked as ever, and waited for.
    final zeni = await open(
      tester,
      server: FakeSupabase()..missing.add('offline_kinds'),
    );
    zeni.server.failures['set_transaction_category'] = const FakePostgrestError(
      'XX000',
      'down',
    );
    await put(zeni, 'Restaurants');
    await zeni.wait(QuickSort.patience);
    await zeni.see('Something went wrong. Please try again.');
    await zeni.see('0 of 8');

    zeni.server.failures.clear();
    for (var i = 0; i < 5; i++) {
      await zeni.tap('Later');
    }
    await zeni.see('Le Comptoir');
    await put(zeni, 'Restaurants');
    await zeni.see('Well done!');
    await zeni.see('5 are left for later.');
    await zeni.wait(QuickSort.patience);
    expect(stored(zeni, 'LE COMPTOIR'), {'restaurants'});
  });

  testWidgets('what waits for later is not lost', (tester) async {
    final zeni = await open(tester);
    for (var i = 0; i < 6; i++) {
      await zeni.tap('Later');
    }
    await zeni.see('8 are left for later.');
    zeni.dontSee('Well done!');
    await zeni.tap('Done');
    await zeni.see('8 transactions to sort');
  });

  testWidgets('without anything to sort, the page says so', (tester) async {
    final zeni = await ZeniTester.start(tester);
    for (final row in zeni.server.data.transactions) {
      if ('${row['category_id']}'.endsWith('uncategorized')) {
        row['category_id'] = DemoHousehold.category(
          DemoHousehold.meSpace,
          'other',
        );
        row['version'] = 2;
      }
    }
    await zeni.leaveFor(const Duration(minutes: 10));
    zeni.dontSee(RegExp('to sort'));
    await zeni.see('Néo Banque: the link expires in 5 days');
  });

  testWidgets('a decision the server fails on is sent again', (tester) async {
    final zeni = await open(tester);
    zeni.server.failures['sort_transaction_once'] = const FakePostgrestError(
      'XX000',
      'down',
    );
    await put(zeni, 'Restaurants');
    await zeni.wait(QuickSort.patience);
    // Nothing waits for the server: the next card is there.
    await zeni.see('3 of 8');
    zeni.dontSee('Something went wrong. Please try again.');
    expect(stored(zeni, 'LE COMPTOIR'), {'uncategorized'});

    zeni.server.failures.clear();
    await zeni.leaveFor(const Duration(minutes: 10));
    expect(stored(zeni, 'LE COMPTOIR'), {'restaurants'});
  });

  testWidgets('a refusal of the server is said', (tester) async {
    final zeni = await open(
      tester,
      server: FakeSupabase()..missing.add('offline_kinds'),
    );
    zeni.server.failures['set_transaction_category'] =
        const FakePostgrestError.forbidden();
    await put(zeni, 'Restaurants');
    await zeni.wait(QuickSort.patience);
    await zeni.see('0 of 8');
    expect(stored(zeni, 'LE COMPTOIR'), {'uncategorized'});
  });
}
