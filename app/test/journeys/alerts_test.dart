import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Choosing what is worth being told.
void main() {
  setUpAll(loadPhoneFonts);

  Future<ZeniTester> open(WidgetTester tester, {FakeSupabase? server}) async {
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Alerts');
    await zeni.see('Tell me when…');
    return zeni;
  }

  /// What the server knows.
  Row settings(ZeniTester zeni) => zeni.server.data.notificationSettings.single;

  /// The thresholds of [budget] on the server, or the usual ones.
  Object? thresholds(ZeniTester zeni, [String? budget]) => zeni
      .server
      .data
      .alertThresholds
      .where((row) => row['budget_id'] == budget)
      .firstOrNull?['percents'];

  testWidgets('each sentence is turned off, and on again', (tester) async {
    final zeni = await open(tester);
    for (final (sentence, column) in [
      ('A budget runs out', 'budget_alerts'),
      ('A subscription starts', 'new_subscriptions'),
      ('A month is over', 'monthly_summaries'),
      ('The link with a bank expires', 'consent_reminders'),
      ('A change needs my approval', 'change_requests'),
      ('Another member makes a change', 'applied_changes'),
    ]) {
      await zeni.tap(sentence);
      expect(settings(zeni)[column], isFalse, reason: sentence);
      await zeni.tap(sentence);
      expect(settings(zeni)[column], isTrue, reason: sentence);
    }
    await zeni.tap('Discreet notifications');
    expect(settings(zeni)['discreet'], isTrue);
  });

  testWidgets('the usual thresholds are a touch away', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('50%');
    await zeni.tap('100%');
    expect(thresholds(zeni), [50, 80]);

    await zeni.tap('Other…');
    await zeni.type('Percentage of the budget', '1000');
    await zeni.tap('Save');
    await zeni.see('Between 1 and 999');
    await zeni.type('Percentage of the budget', '95 %');
    zeni.dontSee('Between 1 and 999');
    await zeni.tap('Save');
    expect(thresholds(zeni), [50, 80, 95]);
    // Its chip only shows as long as it is chosen.
    await zeni.tap('95%');
    zeni.dontSee('95%');
    expect(thresholds(zeni), [50, 80]);

    // Details of what is turned off do not matter.
    await zeni.tap('A budget runs out');
    zeni.dontSee('50%');
  });

  testWidgets('the budgets of a group can stay silent', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Also for the budgets of Maison');
    expect(zeni.server.data.mutedSpaces.single, {
      'user_id': DemoHousehold.me,
      'space_id': DemoHousehold.homeSpace,
    });

    // Its budgets say so, and lead back here.
    await zeni.back();
    await zeni.back();
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tap('Groceries');
    await zeni.see('Turned off in the settings');
    await zeni.tap('Alerts');
    await zeni.tap('Also for the budgets of Maison');
    expect(zeni.server.data.mutedSpaces, isEmpty);
    await zeni.back();
    await zeni.see('At 80%, 100% of the budget');
  });

  testWidgets('a large expense is chosen with real ones', (tester) async {
    final zeni = await open(tester);
    await zeni.see(
      '3 expenses over the last 3 months, the largest: Régie du Rhône, '
      '€780.00',
    );
    await zeni.tap('€1,000');
    await zeni.see('None over the last 3 months');
    expect(settings(zeni)['large_expense_cents'], 100000);

    await zeni.tap('A large expense goes through');
    expect(settings(zeni)['large_expense_cents'], isNull);
    zeni.dontSee('None over the last 3 months');
    // Back on, it starts from an amount that does not tell too much.
    await zeni.tap('A large expense goes through');
    expect(settings(zeni)['large_expense_cents'], 10000);
    await zeni.see(RegExp('^[4-6] expenses over the last 3 months'));

    await zeni.tapOn(find.text('Other…').last);
    await zeni.see('Another amount');
    await zeni.type('From this amount on:', '0');
    await zeni.tap('Save');
    await zeni.see('Enter an amount greater than zero.');
    await zeni.type('From this amount on:', '149.90');
    await zeni.tap('Save');
    expect(settings(zeni)['large_expense_cents'], 14990);
    await zeni.see('€149.90');
  });

  testWidgets('alone, nothing talks about the others', (tester) async {
    final server = FakeSupabase();
    server.data
      ..spaces.removeWhere((row) => row['id'] == DemoHousehold.homeSpace)
      ..members.removeWhere((row) => row['space_id'] == DemoHousehold.homeSpace)
      ..notifications.removeWhere(
        (row) => row['space_id'] == DemoHousehold.homeSpace,
      );
    final zeni = await open(tester, server: server);
    await zeni.see('The link with a bank expires');
    await zeni.see('Discreet notifications');
    zeni
      ..dontSee(RegExp('^Also for the budgets of'))
      ..dontSee('A change needs my approval')
      ..dontSee('Another member makes a change');
  });

  testWidgets('what the server refuses goes back as it was', (tester) async {
    final zeni = await open(tester);
    zeni.server.failures['notification_settings'] =
        const FakePostgrestError.forbidden();
    await zeni.tap('Discreet notifications');
    await zeni.see(RegExp('sign in again|not allowed|went wrong'));
    final tile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Discreet notifications'),
    );
    expect(tile.value, isFalse);
  });

  testWidgets('without a network, nothing changes', (tester) async {
    final zeni = await open(tester);
    await zeni.loseNetwork();
    for (final label in ['50%', 'Other…', 'A subscription starts']) {
      await zeni.tapOn(find.text(label).first);
      await zeni.see(RegExp('^This waits for the connection'));
      await zeni.tap('Close');
    }
    expect(settings(zeni)['new_subscriptions'], isTrue);
    expect(thresholds(zeni), [80, 100]);
  });

  testWidgets('a budget has its own thresholds, until it follows the others', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.tap('Restaurants');
    await zeni.see('At 80%, 100% of the budget');
    await zeni.tap('Alerts');
    await zeni.see(RegExp('^These are your usual thresholds'));
    zeni.dontSee('Use my usual thresholds');

    // Each part of it is an amount.
    await zeni.tap('120% · €72');
    await zeni.see('This budget has its own thresholds.');
    expect(thresholds(zeni, 'budget-restaurants'), [80, 100, 120]);
    expect(thresholds(zeni), [80, 100]);
    for (final chip in ['80% · €48', '100% · €60', '120% · €72']) {
      await zeni.tap(chip);
    }
    expect(thresholds(zeni, 'budget-restaurants'), isEmpty);
    await zeni.back();
    await zeni.see('None for this budget');

    await zeni.tap('Alerts');
    await zeni.tap('Use my usual thresholds');
    expect(thresholds(zeni, 'budget-restaurants'), isNull);
    await zeni.see(RegExp('^These are your usual thresholds'));
    await zeni.back();
    await zeni.see('At 80%, 100% of the budget');

    // They are about this month, whichever one shows.
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    await zeni.tap('Alerts');
    await zeni.see('100% · €60');
  });

  testWidgets('ten thresholds are enough', (tester) async {
    final server = FakeSupabase();
    server.data.alertThresholds.first['percents'] = [
      for (var percent = 10; percent <= 100; percent += 10) percent,
    ];
    final zeni = await open(tester, server: server);
    await zeni.tap('120%');
    expect(thresholds(zeni), hasLength(10));
    await zeni.tapOn(find.text('Other…').first);
    zeni.dontSee('Another threshold');
    await zeni.tap('10%');
    await zeni.tap('120%');
    expect(thresholds(zeni), [20, 30, 40, 50, 60, 70, 80, 90, 100, 120]);
  });
}
