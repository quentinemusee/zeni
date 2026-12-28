import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/ui/brand_layout.dart';

import 'demo_household.dart';
import 'fake_postgrest.dart';
import 'fake_supabase.dart';
import 'zeni_tester.dart';

/// Gives every monkey another seed, to look for what they have not met yet:
/// `flutter test --dart-define=MONKEY=100 test/journeys/monkey`.
const _more = int.fromEnvironment('MONKEY');

/// Someone who taps, types, scrolls, goes back and presses the keys of a
/// keyboard at random, with a network that comes and goes, notifications to tap
/// or to turn off, a widget to touch or to take off the home screen, and a
/// phone that locks the app when it [locks]. The app must
/// neither crash, nor overflow, nor spin for ever, nor leave a sheet without
/// its page, nor ask the server for something it does not know.
///
/// One in a [hurry] waits neither for what moves nor for the server, that
/// takes its time, and often taps twice. The [server] can be another than the
/// one the app was written for.
void monkey(
  int seed, {
  FakeSupabase? server,
  int steps = 160,
  bool hurry = false,
  bool locks = false,
  Phone phone = Phone.pixel,
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) => testWidgets(
  'a monkey plays with the app (seed ${seed + _more})',
  // Pages that follow each other too fast sometimes make Flutter 3.50.3 fail
  // while it tells a screen reader what they hide (flushSemantics).
  semanticsEnabled: !hurry,
  (tester) async {
    final zeni = await ZeniTester.start(
      tester,
      server: server,
      locks: locks,
      phone: phone,
      locale: locale,
      brightness: brightness,
      textScale: textScale,
    );
    final monkey = _Monkey(zeni, Random(seed + _more), inHurry: hurry);
    try {
      for (var step = 0; step < steps; step++) {
        await monkey.play();
        final Object? error = tester.takeException();
        if (error != null && !_isFromFlutter(error)) {
          fail([error, if (error is Error) error.stackTrace].join('\n'));
        }
        expect(_page, findsWidgets);
        expect(_leftAlone, findsNothing);
      }
      // The network is back: the app works as if nothing had happened.
      zeni.deviceAuth.answer = DeviceAuthResult.granted;
      zeni.server
        ..failures.clear()
        ..latency = Duration.zero;
      await zeni.settle();
      await zeni.findNetwork();
      await zeni.leaveFor(const Duration(hours: 1));
      expect(tester.takeException(), isNull);
      expect(_lock, findsNothing);
    } on TestFailure catch (failure) {
      fail('${failure.message}\nAfter:\n${monkey.story.join('\n')}');
    }
  },
);

/// Two messages in a row while a page opens, then Back: Flutter does not find
/// again the message that it was moving along. It only minds in debug mode.
bool _isFromFlutter(Object error) =>
    error is Error && '${error.stackTrace}'.contains('_HeroFlight.divert');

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

const List<LogicalKeyboardKey> _keys = [
  LogicalKeyboardKey.tab,
  LogicalKeyboardKey.arrowDown,
  LogicalKeyboardKey.arrowUp,
  LogicalKeyboardKey.arrowLeft,
  LogicalKeyboardKey.arrowRight,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.space,
  LogicalKeyboardKey.escape,
];

class _Monkey {
  new(this._zeni, this._random, {required this._inHurry});

  final ZeniTester _zeni;
  final Random _random;
  final bool _inHurry;

  /// What it has done so far.
  final story = <String>[];

  T _oneOf<T>(List<T> choices) => choices[_random.nextInt(choices.length)];

  /// Does something at random, then looks at what it gives.
  Future<void> play() async {
    await _act();
    _inHurry ? await _glance() : await _zeni.settle();
  }

  Future<void> _act() async {
    final tester = _zeni.tester;
    switch (_random.nextInt(26)) {
      case < 12:
        final targets = _touchable().hitTestable().evaluate().toList();
        if (targets.isEmpty) return await _goBack();
        final chosen = _oneOf(targets);
        final target = find.byElementPredicate((element) => element == chosen);
        story.add('tap ${_nameOf(target)}');
        final place = tester.getCenter(target);
        await tester.tapAt(place);
        if (_inHurry && _random.nextInt(4) == 0) {
          story.add('  and again');
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(place);
        }
      case < 14:
        final fields = find.byType(EditableText).hitTestable();
        if (fields.evaluate().isEmpty) return await _goBack();
        final text = _oneOf(_texts);
        story.add('type "$text"');
        await tester.enterText(fields.first, text);
      case < 16:
        await _goBack();
      case < 18:
        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        final from = Offset(
          size.width * _random.nextDouble(),
          size.height * (0.2 + 0.6 * _random.nextDouble()),
        );
        final way = _oneOf(const [
          Offset(0, -300),
          Offset(0, 300),
          Offset(200, 0),
        ]);
        story.add('fling from $from by $way');
        await tester.flingFrom(from, way, 1200);
      case 18:
        final connected = _zeni.server.offline;
        _zeni.server.offline = !connected;
        // The phone may well see a network that leads nowhere.
        final known = _random.nextBool();
        if (known) _zeni.network.change(connected: connected);
        story.add(
          '${connected ? 'find' : 'lose'} the network'
          '${known ? '' : ' without a word'}',
        );
      case 19:
        final link = _oneOf(_links);
        story.add('open $link');
        await _zeni.sendLink(link);
      case 20:
        // An older server has never sent any.
        if (_zeni.server.missing.contains('notifications')) {
          return await _goBack();
        }
        final pushed = 'notification-${_random.nextInt(7)}';
        story.add('tap $pushed in the status bar');
        _zeni.pushes.tap(pushed);
      case 21:
        final space = _oneOf(const [
          null,
          DemoHousehold.meSpace,
          DemoHousehold.homeSpace,
          'space-left',
        ]);
        final budget = _oneOf(const [
          null,
          'budget-restaurants',
          'budget-home-groceries',
          'budget-left',
        ]);
        story.add('touch $budget of $space on the widget');
        _zeni.homeWidget.tap(spaceId: space, budgetId: budget);
      case 22:
        await _leave();
      default:
        final key = _oneOf(_keys);
        story.add('press ${key.debugName}');
        await tester.sendKeyEvent(key);
    }
  }

  Future<void> _goBack() async {
    story.add('back');
    // No finger is faster than a frame, and go_router needs the one of the
    // page that comes.
    await _zeni.tester.pump();
    await _zeni.tester.binding.handlePopRoute();
  }

  /// Leaves the app for a while: something may have changed since.
  Future<void> _leave() async {
    final failures = _zeni.server.failures;
    if (failures.isEmpty) {
      final name = _oneOf(FakeSupabase().functions.keys.toList());
      failures[name] = _oneOf(const [
        FakePostgrestError.forbidden(),
        FakePostgrestError.invalid('no'),
      ]);
      story.add('$name fails');
    } else {
      failures.clear();
      story.add('nothing fails');
    }
    final answer = _oneOf(const [
      DeviceAuthResult.granted,
      DeviceAuthResult.granted,
      DeviceAuthResult.refused,
      DeviceAuthResult.interrupted,
    ]);
    _zeni.deviceAuth.answer = answer;
    final alerts = _zeni.pushes.current = _oneOf(PushStatus.values);
    final hasWidget = _random.nextBool();
    hasWidget ? _zeni.homeWidget.place() : _zeni.homeWidget.remove();
    story.add(
      'leave, then $answer, with the notifications ${alerts.name} '
      'and ${hasWidget ? 'a' : 'no'} widget',
    );
    await _zeni.leaveFor(Duration(minutes: _random.nextInt(600)));
  }

  /// Looks at the app for a moment, seldom long enough to see everything.
  Future<void> _glance() async {
    if (_random.nextInt(8) == 0) {
      final latency = _oneOf(const [0, 100, 400, 1500]);
      _zeni.server.latency = Duration(milliseconds: latency);
      story.add('  the server takes $latency ms');
    }
    if (_random.nextInt(8) == 0) {
      story.add('  everything is there');
      return await _zeni.settle();
    }
    final frames = _oneOf(const [1, 1, 2, 4, 8]);
    for (var i = 0; i < frames; i++) {
      await _zeni.turn(Duration(milliseconds: _oneOf(const [16, 50, 120])));
    }
  }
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
