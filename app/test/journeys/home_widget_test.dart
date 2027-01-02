import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/device_auth.dart';

import '../support/demo_household.dart';
import '../support/zeni_tester.dart';

/// The widget of the home screen: what is available, without opening the app,
/// and nothing that the app hides.
void main() {
  setUpAll(loadPhoneFonts);

  final today = DateTime(2026, 12, 16);
  const offer = 'Show your amounts on the widget?';
  const locked = 'Zeni is locked. Tap to choose to show your amounts here.';

  /// Any amount: in this language, they all start with their currency.
  final amounts = contains('€');

  Future<ZeniTester> withWidget(
    WidgetTester tester, {
    bool locks = false,
  }) async {
    final zeni = await ZeniTester.start(tester, locks: locks);
    zeni.homeWidget.place();
    await zeni.updateWidget();
    return zeni;
  }

  /// The bank tells [cents] more on the account [id].
  void earn(ZeniTester zeni, String id, int cents) {
    final account = zeni.server.data.accounts.singleWhere(
      (account) => account['id'] == id,
    );
    for (final balance in ['balance_cents', 'expected_balance_cents']) {
      if (account[balance] case final int before) {
        account[balance] = before + cents;
      }
    }
  }

  testWidgets('it shows what Home shows, and follows the app', (tester) async {
    final zeni = await withWidget(tester);
    final page = zeni.homeWidget.page(today);
    expect(zeni.homeWidget.space, DemoHousehold.meSpace);
    expect(page['label'], 'Available');
    expect(page['asOf'], isNull);
    await zeni.see('${page['amount']}');
    await zeni.see('${page['pace']}');
    expect(page['status'], 'ahead');
    expect(page['statusLabel'], 'Faster than the month');
    expect(page['budgets'], [
      {
        'id': 'budget-restaurants',
        'name': 'Restaurants',
        'left': '€5 over',
        'share': 1,
        'status': 'over',
      },
      {
        'id': 'budget-transport',
        'name': 'Transport',
        'left': '€50 left',
        'share': 0.724,
        'status': 'ahead',
      },
    ]);

    // The space shown in the app is the one a new widget shows.
    await zeni.tap('Maison');
    await zeni.updateWidget();
    expect(zeni.homeWidget.space, DemoHousehold.homeSpace);
    final home = zeni.homeWidget.page(today);
    await zeni.see('${home['amount']}');
    expect(home['note'], isNull);
    // Groceries are nearly spent, as the month will be by then.
    final end = zeni.homeWidget.page(DateTime(2026, 12, 30));
    expect(end['budgets'], isEmpty);
    expect(end['note'], 'All your budgets are on track');

    // Something was spent.
    earn(zeni, DemoHousehold.joint, -5000);
    zeni.realtime.push();
    await zeni.updateWidget();
    final after = zeni.homeWidget.page(today);
    expect(after['amount'], isNot(home['amount']));
    await zeni.see('${after['amount']}');
  });

  testWidgets('it has the pages of the days to come', (tester) async {
    final zeni = await withWidget(tester);
    final now = zeni.homeWidget.page(today);
    final later = zeni.homeWidget.page(DateTime(2026, 12, 30));
    expect(later['label'], 'Available on Dec 16');
    expect(later['asOf'], 'As of Dec 16');
    expect(later['amount'], now['amount']);
    expect(later['pace'], isNot(now['pace']));
    expect(later['elapsed'], greaterThan(now['elapsed'] as num));
    // By then, the month has caught up with what was spent.
    expect(later['status'], 'onTrack');
    expect(zeni.homeWidget.page(DateTime(2026, 12, 31))['elapsed'], 1);
    expect(() => zeni.homeWidget.page(DateTime(2027)), throwsStateError);
  });

  testWidgets('hidden amounts are hidden there too', (tester) async {
    final zeni = await withWidget(tester);
    expect(zeni.homeWidget.content, amounts);
    await zeni.tapIcon('Hide the amounts');
    await zeni.updateWidget();
    expect(zeni.homeWidget.content, isNot(amounts));
    expect(zeni.homeWidget.page(today)['amount'], '••••');

    // The next launch knows it before it shows anything.
    await zeni.relaunch();
    zeni.homeWidget.place();
    await zeni.updateWidget();
    expect(zeni.homeWidget.content, isNot(amounts));
    await zeni.tapIcon('Show the amounts');
    await zeni.updateWidget();
    expect(zeni.homeWidget.content, amounts);
  });

  testWidgets('a locked app keeps its figures off the home screen', (
    tester,
  ) async {
    final zeni = await withWidget(tester, locks: true);
    expect(zeni.homeWidget.message, locked);
    await zeni.see(offer);
    await zeni.tapIcon('No thanks');
    zeni.dontSee(offer);
    expect(zeni.homeWidget.message, locked);
    await zeni.relaunch();
    await zeni.see('To do');
    zeni.dontSee(offer);

    // Without a lock, there is nothing to hide.
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Amounts on the widget');
    await zeni.tap('Lock the app');
    await zeni.updateWidget();
    zeni.dontSee('Amounts on the widget');
    expect(zeni.homeWidget.content, amounts);
    await zeni.tap('Lock the app');
    await zeni.updateWidget();
    expect(zeni.homeWidget.message, locked);
  });

  testWidgets('its user may let it show them', (tester) async {
    final zeni = await withWidget(tester, locks: true);
    await zeni.tap('Show');
    await zeni.updateWidget();
    zeni.dontSee(offer);
    expect(zeni.homeWidget.content, amounts);

    // Whether the app is open or locked.
    zeni.deviceAuth.answer = null;
    await zeni.leaveFor(const Duration(hours: 1));
    await zeni.see('Your accounts are locked');
    expect(zeni.homeWidget.content, amounts);
    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.tap('Unlock');

    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Amounts on the widget');
    await zeni.updateWidget();
    expect(zeni.homeWidget.message, locked);
    await zeni.tap('Amounts on the widget');
    await zeni.updateWidget();
    expect(zeni.homeWidget.content, amounts);

    // The next user of the phone answers for themselves.
    await zeni.tap('Sign out');
    await zeni.updateWidget();
    expect(zeni.homeWidget.message, 'Tap to sign in to Zeni');
    await zeni.tap('Continue with Google');
    await zeni.see(offer);
    expect(zeni.homeWidget.message, locked);
  });

  testWidgets('it is put on the home screen from the app', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Available');
    await zeni.tap('Keep this amount on the home screen');
    await zeni.updateWidget();
    expect(zeni.homeWidget.content, amounts);
    // Once is enough.
    await zeni.tap('Available');
    await zeni.see('Where does this amount come from?');
    zeni.dontSee('Keep this amount on the home screen');
    await zeni.back();
    await zeni.tapIcon('Profile and settings');
    await zeni.see('Settings');
    zeni.dontSee('Home screen widget');

    // The user takes it away; the phone leaves it to them to put it back.
    zeni.homeWidget
      ..remove()
      ..canAdd = false;
    await zeni.leaveFor(const Duration(seconds: 10));
    await zeni.tap('Home screen widget');
    await zeni.see(RegExp('^Press and hold the home screen'));
    expect(zeni.homeWidget.content, isNull);
  });

  testWidgets('a touch on a locked widget asks to show the amounts', (
    tester,
  ) async {
    final zeni = await withWidget(tester, locks: true);
    // Refused once: the widget still leads to the question.
    await zeni.tapIcon('No thanks');
    zeni.homeWidget.tap(spaceId: DemoHousehold.meSpace);
    await zeni.settle();
    await zeni.see('Show your amounts on the widget?');
    await zeni.tap('Cancel');
    await zeni.updateWidget();
    expect(zeni.homeWidget.message, locked);

    zeni.homeWidget.tap(spaceId: DemoHousehold.meSpace);
    await zeni.settle();
    await zeni.tap('Show');
    await zeni.updateWidget();
    expect(zeni.homeWidget.content, amounts);

    // Nothing left to ask.
    zeni.homeWidget.tap(spaceId: DemoHousehold.meSpace);
    await zeni.settle();
    zeni.dontSee('Show your amounts on the widget?');
  });

  testWidgets('a touch opens what it showed', (tester) async {
    final zeni = await withWidget(tester);
    await zeni.openTab('Accounts');
    await zeni.tapIcon('Add');
    zeni.homeWidget.tap(spaceId: DemoHousehold.homeSpace);
    await zeni.updateWidget();
    // Nothing stays above.
    zeni.dontSee('Bank account');
    await zeni.see('${zeni.homeWidget.page(today)['amount']}');
    expect(zeni.homeWidget.space, DemoHousehold.homeSpace);

    zeni.homeWidget.tap(
      spaceId: DemoHousehold.meSpace,
      budgetId: 'budget-restaurants',
    );
    await zeni.settle();
    await zeni.see(RegExp('over'));
    await zeni.see('Restaurants');
    await zeni.back();
    await zeni.see('Faster than the month');

    // The app was closed, and the user is not in that space any more.
    await zeni.relaunch(
      closed: () =>
          zeni.homeWidget.tap(spaceId: 'space-left', budgetId: 'budget-left'),
    );
    await zeni.see('Faster than the month');
  });

  testWidgets('a locked app opens what was touched once unlocked', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester, locks: true);
    zeni.deviceAuth.answer = null;
    await zeni.relaunch(
      closed: () => zeni.homeWidget.tap(
        spaceId: DemoHousehold.meSpace,
        budgetId: 'budget-restaurants',
      ),
    );
    await zeni.see('Your accounts are locked');
    zeni.dontSee('Restaurants');
    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    await zeni.tap('Unlock');
    await zeni.see('Restaurants');
    await zeni.see(RegExp('over'));
  });

  group('while the app is closed', () {
    testWidgets('it asks the server for news', (tester) async {
      final zeni = await withWidget(tester);
      final before = zeni.homeWidget.page(today)['amount'];
      earn(zeni, DemoHousehold.checking, 100000);
      zeni.server.calls.clear();
      await zeni.closeForWidget(after: const Duration(days: 1));
      final after = zeni.homeWidget.page(DateTime(2026, 12, 17));
      expect(after['label'], 'Available');
      expect(after['amount'], isNot(before));
      expect(
        () => zeni.homeWidget.page(today),
        throwsStateError,
        reason: 'yesterday is over',
      );
      // Only what it shows.
      expect(zeni.server.calls, isNot(contains('transactions')));
      expect(zeni.server.calls, contains('balance_header'));

      // The app says the same once it opens.
      await zeni.relaunch();
      await zeni.see('${after['amount']}');
    });

    testWidgets('it keeps what it has without a network', (tester) async {
      final zeni = await withWidget(tester);
      final content = zeni.homeWidget.content;
      await zeni.closeForWidget();
      zeni.server.offline = true;
      await zeni.bringWidgetNews(after: const Duration(hours: 4));
      expect(zeni.homeWidget.content, content);
      zeni.server.offline = false;
    });

    testWidgets('it asks nothing for a locked app', (tester) async {
      final zeni = await withWidget(tester, locks: true);
      zeni.server.calls.clear();
      await zeni.closeForWidget();
      expect(zeni.homeWidget.message, locked);
      expect(zeni.server.calls, isEmpty);

      await zeni.relaunch();
      await zeni.tap('Show');
      await zeni.closeForWidget(after: const Duration(hours: 4));
      expect(zeni.homeWidget.content, amounts);
      expect(zeni.server.calls, isNotEmpty);
    });

    testWidgets('it hides the amounts that the app hides', (tester) async {
      final zeni = await withWidget(tester);
      await zeni.tapIcon('Hide the amounts');
      await zeni.tap('Maison');
      await zeni.closeForWidget(after: const Duration(days: 1));
      expect(zeni.homeWidget.content, isNot(amounts));
      expect(zeni.homeWidget.space, DemoHousehold.homeSpace);
    });

    testWidgets('it forgets everything once the session is over', (
      tester,
    ) async {
      final zeni = await withWidget(tester);
      await zeni.tapIcon('Profile and settings');
      await zeni.tap('Sign out');
      expect(zeni.homeWidget.message, 'Tap to sign in to Zeni');
      zeni.server.calls.clear();
      await zeni.closeForWidget();
      expect(zeni.homeWidget.message, 'Tap to sign in to Zeni');
      expect(zeni.server.calls, isEmpty);
    });
  });
}
