import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/ui/brand_layout.dart';

import 'demo_household.dart';
import 'fake_postgrest.dart';
import 'fake_supabase.dart';
import 'zeni_tester.dart';

/// Someone who taps, types, scrolls and goes back at random, with a network
/// that comes and goes, notifications to tap or to turn off, and a phone that
/// locks the app when it [locks]. The app must neither crash, nor overflow,
/// nor spin for ever, nor leave a sheet without its page, nor ask the server
/// for something it does not know.
void monkey(
  int seed, {
  int steps = 160,
  bool locks = false,
  Phone phone = Phone.pixel,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => testWidgets('a monkey plays with the app (seed $seed)', (tester) async {
  final random = Random(seed);
  final zeni = await ZeniTester.start(
    tester,
    locks: locks,
    phone: phone,
    locale: locale,
    brightness: brightness,
    textScale: textScale,
  );
  final story = <String>[];
  try {
    for (var step = 0; step < steps; step++) {
      await _play(zeni, random, story);
      final error = tester.takeException();
      if (error != null) fail('$error');
      expect(_page, findsWidgets);
      expect(_leftAlone, findsNothing);
    }
    // The network is back: the app works as if nothing had happened.
    zeni.deviceAuth.answer = DeviceAuthResult.granted;
    zeni.server.failures.clear();
    await zeni.findNetwork();
    await zeni.leaveFor(const Duration(hours: 1));
    expect(tester.takeException(), isNull);
    expect(_lock, findsNothing);
  } on TestFailure catch (failure) {
    fail('${failure.message}\nAfter:\n${story.join('\n')}');
  }
});

/// What hides the pages while the app is locked.
final Finder _lock = find.byIcon(Icons.lock_open);

/// What any page is made of.
final Finder _page = find.byWidgetPredicate(
  (widget) => widget is Scaffold || widget is BrandLayout,
);

/// A sheet or a dialog left without the page it belongs to.
final Finder _leftAlone = find.byElementPredicate(
  (element) =>
      (element.widget is BottomSheet || element.widget is Dialog) &&
      ModalRoute.of(element)!.isFirst,
  description: 'sheet or dialog without a page',
  skipOffstage: false,
);

const _texts = [
  '',
  '12',
  '-3,5',
  '> 50 €',
  'lidl novembre',
  'Été 2027',
  '0',
  'delete',
];

final _links = [
  '/invite?t=${DemoHousehold.invitationToken}',
  '/invite?t=unknown',
  '/bank/return?code=code&state=state',
  '/bank/return?error=access_denied&state=state',
];

/// Does something at random and adds it to the [story].
Future<void> _play(ZeniTester zeni, Random random, List<String> story) async {
  final tester = zeni.tester;
  T oneOf<T>(List<T> choices) => choices[random.nextInt(choices.length)];

  switch (random.nextInt(22)) {
    case < 12:
      final targets = _touchable().hitTestable().evaluate().toList();
      if (targets.isEmpty) return await zeni.back();
      final chosen = oneOf(targets);
      final target = find.byElementPredicate((element) => element == chosen);
      story.add('tap ${_nameOf(target)}');
      await tester.tap(target, warnIfMissed: false);
    case < 14:
      final fields = find.byType(EditableText).hitTestable();
      if (fields.evaluate().isEmpty) return await zeni.back();
      final text = oneOf(_texts);
      story.add('type "$text"');
      await tester.enterText(fields.first, text);
    case < 16:
      story.add('back');
      return await zeni.back();
    case < 18:
      final size = tester.view.physicalSize / tester.view.devicePixelRatio;
      final from = Offset(
        size.width * random.nextDouble(),
        size.height * (0.2 + 0.6 * random.nextDouble()),
      );
      final way = oneOf(const [
        Offset(0, -300),
        Offset(0, 300),
        Offset(200, 0),
      ]);
      story.add('fling from $from by $way');
      await tester.flingFrom(from, way, 1200);
    case 18:
      final connected = zeni.server.offline;
      zeni.server.offline = !connected;
      // The phone may well see a network that leads nowhere.
      final known = random.nextBool();
      if (known) zeni.network.change(connected: connected);
      story.add(
        '${connected ? 'find' : 'lose'} the network'
        '${known ? '' : ' without a word'}',
      );
    case 19:
      final link = oneOf(_links);
      story.add('open $link');
      return await zeni.openLink(link);
    case 20:
      final pushed = 'notification-${random.nextInt(7)}';
      story.add('tap $pushed in the status bar');
      zeni.pushes.tap(pushed);
    default:
      final failing = zeni.server.failures.isEmpty;
      zeni.server.failures.clear();
      if (failing) {
        final name = oneOf(FakeSupabase().functions.keys.toList());
        zeni.server.failures[name] = oneOf(const [
          FakePostgrestError.forbidden(),
          FakePostgrestError.invalid('no'),
        ]);
        story.add('$name fails');
      } else {
        story.add('nothing fails');
      }
      final answer = oneOf(const [
        DeviceAuthResult.granted,
        DeviceAuthResult.granted,
        DeviceAuthResult.refused,
        DeviceAuthResult.interrupted,
      ]);
      zeni.deviceAuth.answer = answer;
      final alerts = zeni.pushes.current = oneOf(PushStatus.values);
      story.add('leave, then $answer, with the notifications ${alerts.name}');
      await zeni.leaveFor(Duration(minutes: random.nextInt(600)));
  }
  await zeni.settle();
}

Finder _touchable() => find.byWidgetPredicate(
  (widget) => switch (widget) {
    InkResponse(:final onTap, :final onLongPress) =>
      onTap != null || onLongPress != null,
    GestureDetector(:final onTap) => onTap != null,
    Switch(:final onChanged) => onChanged != null,
    _ => false,
  },
);

/// The first text or tooltip of a target, to tell what was tapped.
String _nameOf(Finder target) {
  final texts = find
      .descendant(of: target, matching: find.byType(RichText))
      .evaluate()
      .map((e) => (e.widget as RichText).text.toPlainText())
      .join(' | ');
  final tooltip = find
      .ancestor(of: target, matching: find.byType(Tooltip))
      .evaluate()
      .map((e) => (e.widget as Tooltip).message)
      .firstOrNull;
  return tooltip ?? texts;
}
