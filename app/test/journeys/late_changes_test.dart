import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// A change made without a connection is kept on the phone, shown at once
/// and sent when the server can be reached again: once, and never above what
/// someone chose meanwhile.
void main() {
  setUpAll(loadPhoneFonts);

  const kept =
      'Kept on this phone. It will be saved when the connection is back.';
  const mark = 'Not saved yet';
  const once = [
    'sort_transaction_once',
    'split_transaction_once',
    'set_manual_balance_once',
    'share_expense_once',
    'record_settlement_once',
  ];

  // The clock beside what is not saved yet.
  final marks = find.byWidgetPredicate(
    (widget) => widget is Icon && widget.semanticLabel == mark,
  );

  Row transaction(ZeniTester zeni, String label) => zeni
      .server
      .data
      .transactions
      .firstWhere((row) => '${row['raw_label']}'.contains(label));

  String categoryOf(ZeniTester zeni, String label) =>
      '${transaction(zeni, label)['category_id']}'.split('/').last;

  Row pea(ZeniTester zeni) =>
      zeni.server.data.accounts.firstWhere((row) => row['name'] == 'PEA');

  /// What the server was asked to change.
  List<String> changes(ZeniTester zeni) => [
    for (final call in zeni.server.calls)
      if (once.contains(call) ||
          call == 'set_transaction_category' ||
          call == 'split_transaction' ||
          call == 'update_manual_account' ||
          call == 'mark_notifications_read')
        call,
  ];

  Future<ZeniTester> offline(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    zeni.server.calls.clear();
    return zeni;
  }

  /// Sorts Decathlon in Sport from its sheet, and closes it.
  Future<void> sortDecathlon(ZeniTester zeni) async {
    await zeni.openTab('Transactions');
    await zeni.tapOn(find.text('Decathlon Bron').first);
    await zeni.tap('Category');
    await zeni.tap('Sport');
    await zeni.see(mark);
    await zeni.back();
  }

  /// Notes €5,000 as the balance of the PEA.
  Future<void> notePea(ZeniTester zeni) async {
    await zeni.openTab('Accounts');
    await zeni.tap('PEA');
    await zeni.tap('Update the balance');
    await zeni.type('Balance', '5000');
    await zeni.tap('Save');
  }

  group('without a connection', () {
    testWidgets('a transaction is sorted, and saved later', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await zeni.see(kept);
      await zeni.see('1 change kept on this phone');
      expect(marks, findsWidgets);
      expect(changes(zeni), isEmpty);
      expect(categoryOf(zeni, 'DECATHLON'), isNot('sport'));

      // The figures are those of the server, and say so.
      await zeni.openTab('Home');
      await zeni.see('€1,438.40 spent of €1,900');
      await zeni.tap('Without your latest changes');
      await zeni.see(RegExp('^These amounts date from'));
      await zeni.tap('Close');

      await zeni.findNetwork();
      expect(changes(zeni), ['sort_transaction_once']);
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
      zeni
        ..dontSee('Without your latest changes')
        ..dontSee('1 change kept on this phone');
      expect(marks, findsNothing);
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('what is kept can be taken back', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await zeni.tap('Undo');
      zeni.dontSee('1 change kept on this phone');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      zeni.dontSee(mark);
      await zeni.see('To sort');
      await zeni.back();

      // From the list of what waits too.
      await sortDecathlon(zeni);
      await zeni.tap('1 change kept on this phone');
      await zeni.see('Kept on this phone');
      await zeni.see('Decathlon Bron, -€74.99: Sport');
      await zeni.tap('Undo');
      zeni.dontSee('Decathlon Bron, -€74.99: Sport');

      await zeni.findNetwork();
      expect(changes(zeni), isEmpty);
      expect(categoryOf(zeni, 'DECATHLON'), isNot('sport'));
    });

    testWidgets('the quick sort goes on, with those that read alike', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await zeni.tap('8 transactions to sort');
      await zeni.see('Le Comptoir');
      await zeni.tap('Another category');
      // A category cannot be made for it.
      await zeni.type('Find or create a category', 'Coffee');
      await zeni.see('New categories wait for the connection.');
      await tester.enterText(find.byType(TextField), '');
      await zeni.settle();
      await zeni.tap('Restaurants');
      await zeni.see('3 of 8');
      await zeni.back();
      await zeni.see('5 transactions to sort');
      expect(changes(zeni), isEmpty);

      await zeni.findNetwork();
      expect(changes(zeni), ['sort_transaction_once']);
      expect(
        {
          for (final row in zeni.server.data.transactions)
            if ('${row['raw_label']}'.contains('LE COMPTOIR'))
              '${row['category_id']}'.split('/').last,
        },
        {'restaurants'},
      );
      await zeni.see('5 transactions to sort');
    });

    testWidgets('a transaction is split', (tester) async {
      final zeni = await offline(tester);
      await zeni.openTab('Transactions');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      await zeni.tap('Split');
      await zeni.tap('Uncategorized');
      await zeni.tap('Sport');
      await zeni.type('Amount', '30');
      await zeni.tap('Category');
      await zeni.tap('Gifts');
      await zeni.tap('Save');
      await zeni.see(kept);
      await zeni.see(RegExp('^Split · '));
      await zeni.tap('1 change kept on this phone');
      await zeni.see('Decathlon Bron, -€74.99: split in 2');
      await zeni.back();
      expect(changes(zeni), isEmpty);

      await zeni.findNetwork();
      expect(changes(zeni), ['split_transaction_once']);
      expect(transaction(zeni, 'DECATHLON')['split_count'], 2);
    });

    testWidgets('the parts of a shared expense wait for the connection', (
      tester,
    ) async {
      final zeni = await offline(tester);
      final shared = zeni.server.data.transactions.firstWhere(
        (row) =>
            row['shared_space_id'] != null &&
            row['paid_by'] == DemoHousehold.me,
      );
      // Whatever the way that leads to the form.
      await zeni.openLink('/transactions/split/${shared['id']}');
      await zeni.type('Amount', '10');
      await zeni.tap('Category');
      await zeni.tap('Gifts');
      await zeni.tap('Save');
      await zeni.see(RegExp('^This waits for the connection'));
      zeni.dontSee('No connection. Check your network and try again.');
      await zeni.tap('Close');
      await zeni.back();
      zeni.dontSee(RegExp('kept on this phone'));
      expect(changes(zeni), isEmpty);
    });

    testWidgets('a balance is noted, and nothing else of the account', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await zeni.openTab('Accounts');
      await zeni.tap('PEA');
      await zeni.tap('Update the balance');
      await zeni.see('Without a connection, only the balance can be changed.');
      expect(
        tester.widget<TextField>(find.widgetWithText(TextField, 'PEA')).enabled,
        isFalse,
      );
      await zeni.type('Balance', '5000');
      await zeni.tap('Save');
      await zeni.see(kept);
      await zeni.see('€5,000.00');
      await zeni.back();
      await zeni.see('Without your latest changes');
      expect(changes(zeni), isEmpty);
      expect(pea(zeni)['balance_cents'], 563210);

      await zeni.findNetwork();
      expect(changes(zeni), ['set_manual_balance_once']);
      expect(pea(zeni)['balance_cents'], 500000);
      zeni.dontSee('Without your latest changes');
    });

    testWidgets('what is seen is read', (tester) async {
      final zeni = await offline(tester);
      await zeni.tapIcon('Activity, 3 new');
      await zeni.see('New');
      await zeni.back();
      // Nothing to tell: it is not a change the user made.
      zeni.dontSee(RegExp('kept on this phone'));
      await zeni.tapIcon('Activity');
      zeni.dontSee('New');
      await zeni.back();

      await zeni.findNetwork();
      expect(changes(zeni), ['mark_notifications_read']);
      expect(
        zeni.server.data.notifications.where((row) => row['read_at'] == null),
        isEmpty,
      );
    });

    testWidgets('the rest still waits for the connection', (tester) async {
      final zeni = await offline(tester);
      const explanation =
          'This waits for the connection. Sorting your transactions and '
          'noting a balance still work, and so do sharing an expense and '
          'settling a debt.';
      await zeni.openTab('Budget');
      await zeni.tapIcon('Add a goal');
      await zeni.see(explanation);
    });

    testWidgets('a server that takes nothing late keeps nothing', (
      tester,
    ) async {
      final server = FakeSupabase()..missing.addAll([...once, 'offline_kinds']);
      final zeni = await ZeniTester.start(tester, server: server);
      await zeni.loseNetwork();
      await zeni.openTab('Transactions');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      await zeni.tap('Category');
      await zeni.see(
        'You can look at everything, but nothing can be changed until the '
        'connection is back.',
      );
      await zeni.tap('Close');
      await zeni.back();
      await zeni.openTab('Home');
      await zeni.tapIcon('Activity, 3 new');
      await zeni.back();
      await zeni.findNetwork();
      // Read as ever, once the server answers.
      await zeni.tapIcon('Activity, 3 new');
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('the app closes and opens: nothing is lost', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await zeni.relaunch();
      await zeni.see('1 change kept on this phone');
      await zeni.openTab('Transactions');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      await zeni.see('Sport');
      await zeni.see(mark);
      await zeni.back();
      await zeni.findNetwork();
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
    });
  });

  group('an answer that never came', () {
    testWidgets('is asked again, and the change is made once', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      // The server does the work, and the network goes before it says so.
      zeni.server.lostAnswers.add('sort_transaction_once');
      await zeni.findNetwork();
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
      await zeni.see('1 change kept on this phone');
      final rules = zeni.server.data.rules.length;

      zeni.server.lostAnswers.clear();
      await zeni.leaveFor(const Duration(minutes: 10));
      zeni.dontSee('1 change kept on this phone');
      expect(changes(zeni), ['sort_transaction_once', 'sort_transaction_once']);
      expect(zeni.server.appliedChanges, hasLength(1));
      expect(zeni.server.data.rules, hasLength(rules));
      expect(marks, findsNothing);
    });

    testWidgets('keeps a change made with a network that leads nowhere', (
      tester,
    ) async {
      final zeni = await ZeniTester.start(tester);
      zeni.server.lostAnswers.add('sort_transaction_once');
      zeni.server.calls.clear();
      await zeni.openTab('Transactions');
      await zeni.tapOn(find.text('Decathlon Bron').first);
      await zeni.tap('Category');
      await zeni.tap('Sport');
      // It may be on the server: there is no taking it back.
      await zeni.see(mark);
      zeni.dontSee('Undo');
      await zeni.back();
      await zeni.see('1 change kept on this phone');
      // It is asked again under its id once the network answers.
      zeni.server.lostAnswers.clear();
      await zeni.findNetwork();
      expect(changes(zeni), ['sort_transaction_once', 'sort_transaction_once']);
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
      expect(marks, findsNothing);
      zeni.dontSee(RegExp('kept on this phone'));
    });
  });

  group('what changed meanwhile', () {
    /// Alex puts Decathlon in [category] by hand.
    void alexSorts(ZeniTester zeni, String category) =>
        zeni.server.functions['set_transaction_category']!.run({
          'p_transaction_id': transaction(zeni, 'DECATHLON')['id'],
          'p_category_id': DemoHousehold.category(
            DemoHousehold.meSpace,
            category,
          ),
          'p_learn': false,
          'p_apply_to_past': false,
        });

    testWidgets('a choice made elsewhere stays, until the user decides', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      alexSorts(zeni, 'gifts');
      await zeni.findNetwork();
      expect(categoryOf(zeni, 'DECATHLON'), 'gifts');

      await zeni.openTab('Home');
      await zeni.see('“Decathlon Bron” was put in Gifts meanwhile.');
      await zeni.tap('Put Sport back');
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
      zeni.dontSee('“Decathlon Bron” was put in Gifts meanwhile.');
    });

    testWidgets('a choice made elsewhere can be kept', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      alexSorts(zeni, 'gifts');
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.tap('Keep Gifts');
      zeni.dontSee('“Decathlon Bron” was put in Gifts meanwhile.');
      expect(categoryOf(zeni, 'DECATHLON'), 'gifts');
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('the same choice made elsewhere is no conflict', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      alexSorts(zeni, 'sport');
      await zeni.findNetwork();
      await zeni.openTab('Home');
      zeni.dontSee(RegExp('meanwhile'));
      expect(zeni.server.appliedChanges.values.single.word, 'applied');
    });

    testWidgets('a transaction that is gone is to sort again', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      zeni.server.data.transactions.remove(transaction(zeni, 'DECATHLON'));
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        'A transaction you had sorted was updated meanwhile. It is to sort '
        'again.',
      );
      await zeni.tap('Sort');
      await zeni.see(RegExp(r'^0 of \d'));
      await zeni.back();
      zeni.dontSee(RegExp('updated meanwhile'));
    });

    testWidgets('a category that is gone asks for another', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      // No longer one of this space, as far as the server tells.
      zeni.server.data.categories.firstWhere(
        (row) =>
            row['id'] == DemoHousehold.category(DemoHousehold.meSpace, 'sport'),
      )['space_id'] = DemoHousehold.partnerSpace;
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        'The category Sport no longer exists. “Decathlon Bron” is to sort '
        'again.',
      );
      await zeni.tap('Choose a category');
      await zeni.tap('Gifts');
      expect(categoryOf(zeni, 'DECATHLON'), 'gifts');
      zeni.dontSee(RegExp('no longer exists'));
    });

    testWidgets('a balance noted elsewhere stays, until the user decides', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await notePea(zeni);
      pea(zeni)['balance_cents'] = 600000;
      await zeni.findNetwork();
      expect(pea(zeni)['balance_cents'], 600000);
      await zeni.openTab('Home');
      await zeni.see(
        'The balance of PEA changed meanwhile: €6,000.00. You had noted '
        '€5,000.00.',
      );
      await zeni.tap('Set €5,000.00');
      expect(pea(zeni)['balance_cents'], 500000);
      zeni.dontSee(RegExp('changed meanwhile'));
    });

    testWidgets('an account that is gone keeps no balance', (tester) async {
      final zeni = await offline(tester);
      await notePea(zeni);
      zeni.server.data.accounts.remove(pea(zeni));
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        'The account PEA is no longer there: its balance was not changed.',
      );
      await zeni.tap('Got it');
      zeni.dontSee(RegExp('no longer there'));
    });

    testWidgets('a change the server fails on can be sent again', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      zeni.server.failures['sort_transaction_once'] = const FakePostgrestError(
        'XX000',
        'down',
      );
      await zeni.findNetwork();
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.openTab('Home');
      await zeni.see('The change to “Decathlon Bron” could not be saved.');
      zeni.server.failures.clear();
      await zeni.tap('Try again');
      zeni.dontSee('The change to “Decathlon Bron” could not be saved.');
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
    });

    testWidgets('changes that can no longer be read are told', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await zeni.relaunch(closed: zeni.waiting.loseKey);
      await zeni.see(
        'Changes made without a connection could not be found on this phone. '
        'Check what you sorted last.',
      );
      await zeni.tap('Got it');
      await zeni.findNetwork();
      expect(changes(zeni), isEmpty);
    });
  });

  group('leaving', () {
    /// The session ends without the user asking for it.
    Future<void> closeSession(ZeniTester zeni) async {
      // The message of the change would cover the way in.
      await zeni.wait(const Duration(seconds: 11));
      await zeni.tester.runAsync(() async {
        try {
          await zeni.server.client.auth.signOut();
        } on Object {
          // It could not tell the server, and is closed none the less.
        }
      });
      await zeni.settle();
    }

    Future<void> openSettings(ZeniTester zeni) async {
      await zeni.openTab('Home');
      await zeni.tapIcon('Profile and settings');
    }

    testWidgets('signing out asks first, and loses what waits', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await openSettings(zeni);
      await zeni.tap('Sign out');
      await zeni.see('1 change is not saved yet. If you sign out, it is lost.');
      await zeni.tap('Stay signed in');
      await zeni.see('1 change kept on this phone');

      await zeni.tap('Sign out');
      await zeni.tapOn(find.widgetWithText(TextButton, 'Sign out'));
      await zeni.see('Continue with Google');
      expect(zeni.waiting.exists, isFalse);
      await zeni.findNetwork();
      await zeni.tap('Continue with Google');
      await zeni.see('Hello Camille');
      expect(changes(zeni), isEmpty);
      expect(categoryOf(zeni, 'DECATHLON'), isNot('sport'));
    });

    testWidgets('signing out sends first what it can', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      // The server is back without the phone having seen a change.
      zeni.server.offline = false;
      await openSettings(zeni);
      await zeni.tap('Sign out');
      await zeni.see('Continue with Google');
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
    });

    testWidgets('deleting the account tells what goes with it', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await openSettings(zeni);
      await zeni.tap('Delete my account');
      await zeni.see('1 change not saved yet');
    });

    testWidgets('a session the server closed keeps the changes for the same '
        'user', (tester) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await closeSession(zeni);
      await zeni.settle();
      await zeni.see('Continue with Google');
      expect(zeni.waiting.exists, isTrue);
      await zeni.findNetwork();
      await zeni.tap('Continue with Google');
      await zeni.see('Hello Camille');
      await zeni.settle();
      expect(changes(zeni), contains('sort_transaction_once'));
      expect(categoryOf(zeni, 'DECATHLON'), 'sport');
    });

    testWidgets('the next user of the phone finds and sends nothing', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await sortDecathlon(zeni);
      await closeSession(zeni);
      await zeni.settle();
      await zeni.see('Continue with Google');

      zeni.server.user = DemoHousehold.partner;
      await zeni.findNetwork();
      await zeni.tap('Continue with Google');
      await zeni.settle();
      zeni
        ..dontSee(RegExp('kept on this phone'))
        ..dontSee(RegExp('could not be found'));
      expect(changes(zeni), isEmpty);
      expect(categoryOf(zeni, 'DECATHLON'), isNot('sport'));
      expect(zeni.waiting.exists, isFalse);
    });
  });
}
