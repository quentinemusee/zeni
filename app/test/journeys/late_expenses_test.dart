import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Row;

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/zeni_tester.dart';

/// Expenses shared and repayments noted without a connection: kept on the
/// phone, sent once, and never counted twice nor put above what someone did
/// meanwhile.
void main() {
  setUpAll(loadPhoneFonts);

  const home = DemoHousehold.homeSpace;
  const me = DemoHousehold.me;
  const partner = DemoHousehold.partner;
  const mark = 'Not saved yet';
  const search = 'Lidl, > 50 €, November…';
  const debt = 'You owe €53.53 to Alex Martin';
  const paid = 'You paid €53.53 to Alex Martin';
  const shareOnce = 'share_expense_once';
  const settleOnce = 'record_settlement_once';

  // The clock beside what is not saved yet.
  final marks = find.byWidgetPredicate(
    (widget) => widget is Icon && widget.semanticLabel == mark,
  );

  /// The last EDF bill: the first of the list.
  Row edf(ZeniTester zeni) => zeni.server.data.transactions
      .where((row) => '${row['raw_label']}'.contains('EDF'))
      .reduce(
        (one, other) =>
            '${one['booked_at']}'.compareTo('${other['booked_at']}') > 0
            ? one
            : other,
      );

  /// How the EDF bill is shared, on the server.
  Row? sharing(ZeniTester zeni) => zeni.server.data.sharedExpenses
      .where((row) => row['transaction_id'] == edf(zeni)['id'])
      .firstOrNull;

  /// The repayments the server has, but the one of the demonstration.
  List<Row> payments(ZeniTester zeni) =>
      zeni.server.data.settlements.skip(1).toList();

  /// What the server was asked to change.
  List<String> changes(ZeniTester zeni) => [
    for (final call in zeni.server.calls)
      if (call.contains('_settlement') ||
          call.startsWith('share_expense') ||
          call == 'unshare_expense' ||
          call == 'set_shared_expense_shares' ||
          call == 'sort_transaction_once')
        call,
  ];

  /// [name] as another phone, or this one online, asks it.
  void ask(ZeniTester zeni, String name, Row params) =>
      zeni.server.functions[name]!.run(params);

  Future<ZeniTester> offline(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.loseNetwork();
    zeni.server.calls.clear();
    return zeni;
  }

  Future<void> openEdf(ZeniTester zeni) async {
    await zeni.openTab('Transactions');
    await zeni.type(search, 'edf');
    await zeni.tapOn(find.text('EDF Clients').first);
  }

  /// Shares the EDF bill with Maison from its sheet, that stays open.
  Future<void> shareEdf(ZeniTester zeni) async {
    await openEdf(zeni);
    await zeni.tap('Shared expense');
    await zeni.see(RegExp('visible to the members of Maison'));
    await zeni.tap('Share');
    await zeni.see('Shared with Maison');
  }

  /// Notes on the home screen of Maison that the debt was paid.
  Future<void> settleDebt(ZeniTester zeni) async {
    await zeni.tap('Maison');
    await zeni.see(debt);
    await zeni.tap('Settle');
    await zeni.see('Record that you paid €53.53 to Alex Martin?');
    await zeni.tapOn(find.text('Settle').last);
  }

  Future<void> openBalance(ZeniTester zeni) async {
    await zeni.tap('Shared space');
    await zeni.tap('Balance');
  }

  group('an expense', () {
    testWidgets('is shared, and saved later', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.see(mark);
      await zeni.see(RegExp('Paid by you'));
      expect(changes(zeni), isEmpty);
      expect(sharing(zeni), isNull);
      await zeni.back();
      await zeni.tap('1 change kept on this phone');
      await zeni.see(RegExp(r'^EDF Clients, .*: shared with Maison$'));
      await zeni.back();

      // The figures of both spaces are those of the server, and say so.
      await zeni.openTab('Home');
      await zeni.see('Without your latest changes');
      await zeni.tap('Maison');
      await openBalance(zeni);
      await zeni.see(debt);
      await zeni.see('Without your latest changes');
      await zeni.see('EDF Clients');
      await zeni.back();

      await zeni.findNetwork();
      expect(changes(zeni), [shareOnce]);
      expect(sharing(zeni)?['space_id'], home);
      expect(sharing(zeni)?['shared_expense_shares'], hasLength(2));
      zeni.dontSee(RegExp('kept on this phone'));
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('is shared in part, with the shares chosen', (tester) async {
      final zeni = await offline(tester);
      await openEdf(zeni);
      await zeni.tap('Shared expense');
      await zeni.type('Shared amount', '30');
      await zeni.tap('Amounts per member');
      await zeni.type('Camille Moreau (you)', '10');
      await zeni.type('Alex Martin', '20');
      await zeni.tap('Share');
      await zeni.see('Paid by you · -€30.00');
      await zeni.see('-€20.00');

      // Changed before it left: one change, with the last shares.
      await zeni.tap('Change the split');
      await zeni.type('Camille Moreau (you)', '5');
      await zeni.type('Alex Martin', '25');
      await zeni.tap('Save');
      await zeni.see('-€25.00');
      await zeni.back();
      await zeni.see('1 change kept on this phone');

      await zeni.findNetwork();
      expect(changes(zeni), [shareOnce]);
      expect(sharing(zeni)?['amount_cents'], -3000);
      expect(
        {
          for (final share
              in (sharing(zeni)!['shared_expense_shares']! as List).cast<Row>())
            share['user_id']: share['amount_cents'],
        },
        {me: -500, partner: -2500},
      );
    });

    testWidgets('is taken back before it is sent', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      // The one of the sheet, above the message.
      await zeni.tapOn(find.text('Undo').last);
      zeni
        ..dontSee('Shared with Maison')
        ..dontSee(mark);
      await zeni.see('Energy');

      // Stopping to share it leaves nothing to send either.
      await zeni.back();
      await shareEdf(zeni);
      await zeni.tap('Stop sharing');
      await zeni.see(RegExp('^Take this expense back from the group?'));
      await zeni.tapOn(find.text('Stop sharing').last);
      zeni.dontSee('Shared with Maison');
      await zeni.back();
      zeni.dontSee(RegExp('kept on this phone'));
      await zeni.findNetwork();
      expect(changes(zeni), isEmpty);
    });

    testWidgets('stops being shared, then is sorted', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.server.data.shareExpense(edf(zeni), home, me);
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.loseNetwork();
      zeni.server.calls.clear();
      await openEdf(zeni);
      await zeni.tap('Stop sharing');
      await zeni.tapOn(find.text('Stop sharing').last);
      zeni.dontSee('Shared with Maison');
      await zeni.tap('Category');
      await zeni.tap('Gifts');
      await zeni.tap('This one only');
      await zeni.back();
      await zeni.tap('2 changes kept on this phone');
      await zeni.see(
        RegExp(r'^EDF Clients, .*: no longer shared with Maison$'),
      );
      await zeni.back();

      await zeni.findNetwork();
      expect(changes(zeni), [shareOnce, 'sort_transaction_once']);
      expect(sharing(zeni), isNull);
      expect('${edf(zeni)['category_id']}', endsWith('/gifts'));
    });

    testWidgets('is divided again', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.server.data.shareExpense(edf(zeni), home, me, part: -3000);
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.loseNetwork();
      zeni.server.calls.clear();
      await openEdf(zeni);
      await zeni.tap('Change the split');
      await zeni.type('Camille Moreau (you)', '10');
      await zeni.type('Alex Martin', '20');
      await zeni.tap('Save');
      await zeni.see('-€20.00');
      await zeni.back();
      await zeni.tap('1 change kept on this phone');
      await zeni.see('EDF Clients, -€30.00: new split in Maison');
      await zeni.back();
      await zeni.findNetwork();
      expect(changes(zeni), [shareOnce]);
      expect(sharing(zeni)?['amount_cents'], -3000);
    });

    testWidgets('is shared once when the answer never came', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      zeni.server.lostAnswers.add(shareOnce);
      await zeni.findNetwork();
      expect(sharing(zeni), isNotNull);
      await zeni.see('1 change kept on this phone');
      zeni.server.lostAnswers.clear();
      await zeni.leaveFor(const Duration(minutes: 10));
      zeni.dontSee('1 change kept on this phone');
      expect(changes(zeni), [shareOnce, shareOnce]);
      expect(zeni.server.appliedChanges, hasLength(1));
      expect(zeni.server.data.sharedExpenses, hasLength(4));
    });

    testWidgets('has a category only the group can change online', (
      tester,
    ) async {
      final zeni = await offline(tester);
      await zeni.openTab('Transactions');
      await zeni.type(search, 'carrefour');
      await zeni.tapOn(find.text('Carrefour Market Lyon').first);
      await zeni.see('Shared with Maison');
      await zeni.tap('Category in the group');
      await zeni.see(RegExp('^This waits for the connection'));
      expect(changes(zeni), isEmpty);
    });
  });

  group('an expense that comes back', () {
    testWidgets('was shared otherwise meanwhile', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      // From another phone of the same user.
      zeni.server.data.shareExpense(edf(zeni), home, me, part: -1000);
      await zeni.findNetwork();
      expect(sharing(zeni)?['amount_cents'], -1000);
      await zeni.openTab('Home');
      const card =
          '“EDF Clients” was shared differently meanwhile. Your change was '
          'not kept.';
      await zeni.see(card);
      await zeni.tap('Try again');
      expect(sharing(zeni)?['amount_cents'], edf(zeni)['amount_cents']);
      expect(changes(zeni), [shareOnce, shareOnce]);
      zeni.dontSee(card);
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('can stay as it was shared', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      zeni.server.data.shareExpense(edf(zeni), home, me, part: -1000);
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.tap('Leave it');
      zeni.dontSee(RegExp('shared differently meanwhile'));
      expect(sharing(zeni)?['amount_cents'], -1000);
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('is no longer there', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      zeni.server.data.transactions.remove(edf(zeni));
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        '“EDF Clients” was updated by your bank meanwhile. Look at how it is '
        'shared.',
      );
      await zeni.tap('Got it');
      zeni.dontSee(RegExp('updated by your bank'));
    });

    testWidgets('was for a group the user is no longer in', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      zeni.server.data.members.removeWhere(
        (row) => row['space_id'] == home && row['user_id'] == me,
      );
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        'Not saved: “EDF Clients”. You are no longer in the group Maison.',
      );
      expect(sharing(zeni), isNull);
    });

    testWidgets('was divided with someone who left', (tester) async {
      final zeni = await offline(tester);
      await openEdf(zeni);
      await zeni.tap('Shared expense');
      await zeni.type('Shared amount', '30');
      await zeni.tap('Amounts per member');
      await zeni.type('Camille Moreau (you)', '10');
      await zeni.type('Alex Martin', '20');
      await zeni.tap('Share');
      await zeni.back();
      zeni.server.data.members.removeWhere(
        (row) => row['space_id'] == home && row['user_id'] == partner,
      );
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        'Not saved: “EDF Clients”. Someone it concerns left the group Maison.',
      );
      await zeni.tap('See');
      await zeni.see('Shared expense');
      expect(sharing(zeni), isNull);
    });

    testWidgets('was refused', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      edf(zeni)['currency'] = 'CHF';
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see('The change to “EDF Clients” could not be saved.');
      expect(sharing(zeni), isNull);
    });

    testWidgets('made the server fail, and is sent again', (tester) async {
      final zeni = await offline(tester);
      await shareEdf(zeni);
      await zeni.back();
      zeni.server.failures[shareOnce] = const FakePostgrestError(
        'XX000',
        'down',
      );
      await zeni.findNetwork();
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.openTab('Home');
      await zeni.see('The change to “EDF Clients” could not be saved.');
      zeni.server.failures.clear();
      await zeni.tap('Try again');
      expect(sharing(zeni), isNotNull);
    });
  });

  group('a repayment', () {
    testWidgets('is noted, and counted once', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      // The debt stays as the server said it, and cannot be settled twice.
      await zeni.see(debt);
      zeni.dontSee('Settle');
      expect(marks, findsWidgets);
      await openBalance(zeni);
      await zeni.see(debt);
      await zeni.see('Without your latest changes');
      await zeni.see(paid);
      await zeni.see(RegExp('· $mark\$'));
      expect(changes(zeni), isEmpty);

      zeni.server.lostAnswers.add(settleOnce);
      await zeni.findNetwork();
      zeni.server.lostAnswers.clear();
      await zeni.leaveFor(const Duration(minutes: 10));
      expect(changes(zeni), [settleOnce, settleOnce]);
      expect(payments(zeni), hasLength(1));
      zeni.dontSee(debt);
      await zeni.see(paid);
      expect(showing(paid), findsOneWidget);
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('is taken back before it is sent', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      await openBalance(zeni);
      await zeni.tapOn(find.widgetWithText(TextButton, 'Undo').last);
      zeni.dontSee(paid);
      await zeni.see('Settle');
      await zeni.findNetwork();
      expect(changes(zeni), isEmpty);
    });

    testWidgets('is asked again when its answer never came', (tester) async {
      final zeni = await ZeniTester.start(tester);
      zeni.server.lostAnswers.add(settleOnce);
      zeni.server.calls.clear();
      await settleDebt(zeni);
      await zeni.settle();
      zeni.server.lostAnswers.clear();
      await zeni.findNetwork();
      // The server had it: the same one is not counted again.
      expect(changes(zeni), [settleOnce, settleOnce]);
      expect(payments(zeni), hasLength(1));
      zeni.dontSee(debt);
    });

    /// Alex notes the same payment on another phone.
    void alexSettles(ZeniTester zeni) {
      ask(zeni, 'record_settlement', {
        'p_space_id': home,
        'p_from': me,
        'p_to': partner,
        'p_amount_cents': 5353,
        'p_currency': 'EUR',
      });
      zeni.server.data.settlements.last['created_by'] = partner;
    }

    const card =
        'Not counted: “$paid”. Another repayment between the same people was '
        'noted meanwhile, perhaps the same one.';

    testWidgets('noted by both members counts once', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      alexSettles(zeni);
      await zeni.findNetwork();
      expect(payments(zeni), hasLength(1));
      await zeni.see(card);
      await zeni.tap('Leave it');
      zeni.dontSee(card);
      expect(payments(zeni), hasLength(1));
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('that is another one is recorded too', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      alexSettles(zeni);
      await zeni.findNetwork();
      await zeni.see(card);
      // Two quick taps count once.
      await tester.tap(find.text('Record it too'));
      await tester.tap(find.text('Record it too'));
      await zeni.settle();
      zeni.dontSee(card);
      expect(payments(zeni), hasLength(2));
      expect(zeni.waiting.exists, isFalse);
    });

    testWidgets('in a group the user left is not saved', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      zeni.server.data.members.removeWhere(
        (row) => row['space_id'] == home && row['user_id'] == me,
      );
      await zeni.findNetwork();
      await zeni.openTab('Home');
      await zeni.see(
        'Not saved: “$paid”. You are no longer in the group Maison.',
      );
      await zeni.tap('Got it');
      expect(payments(zeni), isEmpty);
    });

    testWidgets('to someone who left is not saved', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      zeni.server.data.members.removeWhere(
        (row) => row['space_id'] == home && row['user_id'] == partner,
      );
      await zeni.findNetwork();
      await zeni.see(
        'Not saved: “$paid”. Someone it concerns left the group Maison.',
      );
      expect(payments(zeni), isEmpty);
    });

    testWidgets('made the server fail, and is sent again', (tester) async {
      final zeni = await offline(tester);
      await settleDebt(zeni);
      zeni.server.failures[settleOnce] = const FakePostgrestError(
        'XX000',
        'down',
      );
      await zeni.findNetwork();
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.leaveFor(const Duration(minutes: 10));
      await zeni.see('The change to “$paid” could not be saved.');
      zeni.server.failures.clear();
      await zeni.tap('Try again');
      expect(payments(zeni), hasLength(1));
      zeni.dontSee(debt);
    });

    testWidgets('of the past is deleted online only', (tester) async {
      final zeni = await offline(tester);
      await zeni.tap('Maison');
      await openBalance(zeni);
      await zeni.tapOn(find.byTooltip('Delete').first);
      await zeni.see(RegExp('^This waits for the connection'));
      expect(zeni.server.data.settlements, hasLength(1));
    });
  });

  testWidgets('signing out tells what is lost', (tester) async {
    final zeni = await offline(tester);
    await shareEdf(zeni);
    await zeni.back();
    await zeni.openTab('Home');
    await settleDebt(zeni);
    await zeni.tapIcon('Profile and settings');
    await zeni.tap('Sign out');
    await zeni.see(
      '2 changes are not saved yet. If you sign out, they are lost.',
    );
    await zeni.tapOn(find.widgetWithText(TextButton, 'Sign out').last);
    await zeni.see('Continue with Google');
    expect(zeni.waiting.exists, isFalse);
  });

  testWidgets('a server that does not take them late keeps none', (
    tester,
  ) async {
    final server = FakeSupabase();
    server.functions['offline_kinds'] = FakeFunction(
      const [],
      returns: 'array',
      (p) => const ['sort', 'split', 'balance', 'read'],
    );
    server.missing.addAll([shareOnce, settleOnce]);
    final zeni = await ZeniTester.start(tester, server: server);
    await zeni.loseNetwork();
    await openEdf(zeni);
    await zeni.tap('Shared expense');
    await zeni.see(RegExp('^This waits for the connection'));
    await zeni.tap('Close');
    await zeni.back();
    await zeni.openTab('Home');
    await zeni.tap('Maison');
    await zeni.tap('Settle');
    await zeni.see(RegExp('^This waits for the connection'));
    expect(zeni.waiting.exists, isFalse);
  });
}
