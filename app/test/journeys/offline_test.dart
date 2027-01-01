import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Without a network, everything already fetched stays readable, and nothing
/// pretends to be saved: but for the few changes the phone keeps
/// (`late_changes_test.dart`), nothing can be changed.
void main() {
  setUpAll(loadPhoneFonts);

  group('without a network', () {
    const strip = 'No connection';
    const explanation =
        'This waits for the connection. Sorting your transactions and noting '
        'a balance still work, and so do sharing an expense and settling a '
        'debt.';

    testWidgets('every page tells the date of what it shows', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.dontSee(strip);
      await zeni.loseNetwork();
      await zeni.see(strip);
      await zeni.see(RegExp('^Data from today at 10:00'));
      await zeni.see('€1,438.40 spent of €1,900');
      for (final tab in ['Accounts', 'Transactions', 'Budget', 'Home']) {
        await zeni.openTab(tab);
        await zeni.see(strip);
      }
      // Above the tabs too.
      await zeni.tapIcon('Profile and settings');
      await zeni.see('Sign out');
      await zeni.see(strip);
      await zeni.back();

      await zeni.findNetwork();
      zeni.dontSee(strip);
    });

    testWidgets('the app opens on what it knew', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.loseNetwork();
      await zeni.relaunch(after: const Duration(days: 1));
      await zeni.see(RegExp('^Data from yesterday at 10:00'));
      await zeni.see('€1,438.40 spent of €1,900');
      await zeni.openTab('Transactions');
      await zeni.see('Decathlon Bron');

      await zeni.relaunch(after: const Duration(days: 3));
      await zeni.see(RegExp('^Data from Dec 16 at 10:00'));

      await zeni.findNetwork();
      zeni.dontSee(strip);
    });

    testWidgets('a first launch tells that nothing is known', (tester) async {
      final server = FakeSupabase()..offline = true;
      final zeni = await ZeniTester.start(tester, server: server);
      await zeni.see(strip);
      zeni.dontSee(RegExp('^Data from'));
      await zeni.findNetwork();
      zeni.dontSee(strip);
      await zeni.see('€1,438.40 spent of €1,900');
    });

    testWidgets('what is not kept is refused, and the app says why', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(tester);
      final reads = zeni.server.calls.toSet();
      await zeni.loseNetwork();
      zeni.server.calls.clear();

      Future<void> refuses(Finder change) async {
        await zeni.tapOn(change);
        await zeni.see(explanation);
        await zeni.tap('Close');
        zeni.dontSee(explanation);
      }

      Finder icon(String tooltip) => find.byTooltip(tooltip);

      await refuses(find.text('Reconnect'));
      await refuses(icon('Add a shared space'));
      await zeni.tap('Maison');
      await refuses(icon('Accept'));
      await refuses(icon('Refuse'));

      await zeni.tap('Shared space');
      await refuses(icon('Rename'));
      await refuses(find.text('Invite'));
      for (final rule in [
        'Trust all changes',
        'Combined view',
        'Personal expenses marked as common',
        'Budget month starts on',
        'Default split of shared expenses',
        'Leave the space',
      ]) {
        await refuses(find.text(rule));
      }
      await zeni.back();

      await zeni.tap('Personal');
      await zeni.openTab('Accounts');
      await refuses(icon('Add'));
      await refuses(find.text('Reconnect'));
      await zeni.tap('PEA');
      // The options open, for the export: each change is refused there.
      await zeni.tapIcon('Account options');
      await refuses(find.text('Change type'));

      await zeni.openTab('Transactions');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      await refuses(find.text('Yearly expense'));
      await zeni.back();
      await zeni.tapIcon('Show menu');
      await zeni.tap('Categories');
      await refuses(find.text('New category'));
      await zeni.back();
      await zeni.tapIcon('Show menu');
      await zeni.tap('Rules');
      await refuses(find.text('New rule'));
      await zeni.back();

      await zeni.openTab('Budget');
      await refuses(icon('Add a goal'));
      await zeni.tap('Restaurants');
      await refuses(icon('Edit the budget'));
      await zeni.back();

      await zeni.openTab('Home');
      await zeni.tapIcon('Profile and settings');
      await refuses(find.text('Camille Moreau'));
      await refuses(find.text('Language'));
      await refuses(find.text('Budget month starts on'));
      await zeni.tap('Delete my account');
      await refuses(find.byType(FilledButton));
      await zeni.back();

      expect(zeni.server.calls.toSet().difference(reads), isEmpty);
    });

    testWidgets('a refused change can look for the connection', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.loseNetwork();
      await zeni.openTab('Budget');
      await zeni.tapIcon('Add a goal');
      await zeni.see(explanation);
      // The server is back without the phone having seen a change.
      zeni.server.offline = false;
      await zeni.tap('Retry');
      zeni
        ..dontSee(explanation)
        ..dontSee(strip);
      await zeni.tapIcon('Add a goal');
      await zeni.see('What do you want to do?');
    });
  });

  // What the phone does not know yet: the network it sees leads nowhere.
  const offline = 'No connection. Check your network and try again.';

  Future<ZeniTester> open(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.offline = true;
    return zeni;
  }

  testWidgets('every tab stays readable', (tester) async {
    final zeni = await open(tester);
    await zeni.see('€1,438.40 spent of €1,900');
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
    await zeni.see('No connection');
    await zeni.see('€1,438.40 spent of €1,900');

    zeni.server.offline = false;
    await zeni.tap('Retry');
    zeni.dontSee('No connection');
  });

  testWidgets('coming back tries again what failed', (tester) async {
    final zeni = await open(tester);
    await zeni.leaveFor(const Duration(minutes: 10));
    await zeni.see('No connection');
    zeni.server.offline = false;
    await zeni.leaveFor(const Duration(seconds: 10));
    zeni.dontSee('No connection');
  });

  testWidgets('a failure of the server does not forbid changes', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    zeni.server.failures['categories'] = const FakePostgrestError(
      'XX000',
      'down',
    );
    await zeni.leaveFor(const Duration(minutes: 10));
    await zeni.see("Your data couldn't be refreshed");
    await zeni.openTab('Budget');
    await zeni.tapIcon('Add a goal');
    await zeni.see('What do you want to do?');
  });

  testWidgets('a category is not said to be saved', (tester) async {
    final zeni = await open(tester);
    await zeni.openTab('Transactions');
    await zeni.tapOn(find.text('Decathlon Bron').first);
    await zeni.tap('Category');
    await zeni.tap('Sport');
    // No answer came: the phone keeps it, and says that it is not saved.
    await zeni.see('Sport');
    await zeni.see('Not saved yet');
    expect(
      zeni.server.data.transactions.firstWhere(
        (row) => '${row['raw_label']}'.contains('DECATHLON'),
      )['category_id'],
      isNot('space-me/sport'),
    );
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

  testWidgets('a debt stays due until its repayment is saved', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Maison');
    await zeni.tap('Settle');
    await zeni.tapOn(find.text('Settle').last);
    await zeni.see(RegExp('^Kept on this phone'));
    await zeni.see('You owe €53.53 to Alex Martin');
    expect(zeni.server.data.settlements, hasLength(1));
  });

  testWidgets('a decision of the quick sort waits for an answer', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('8 transactions to sort');
    await zeni.see('Le Comptoir');
    final before = zeni.server.data.transactions
        .where((row) => row['category_id'] == null)
        .length;
    await zeni.tap('Another category');
    await zeni.tap('Restaurants');
    await zeni.wait(const Duration(seconds: 5));
    // Kept until an answer comes, never told as saved.
    zeni.dontSee(offline);
    await zeni.back();
    await zeni.see(RegExp('kept on this phone'));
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
