import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:zeni/app/app.dart';
import 'package:zeni/app/home_widget_refresh.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/mistakes.dart';
import 'package:zeni/core/platform/app_version.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/live_changes.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';

import 'fake_platform.dart';
import 'fake_supabase.dart';

/// A phone screen.
enum Phone {
  /// Most Android phones of the last years.
  pixel(Size(412, 915)),

  /// A small phone, where layouts break first.
  small(Size(360, 640));

  new(this.size);

  final Size size;
}

/// What shows [text]: the whole text of a widget when it is a [String],
/// else a part of it.
Finder showing(Pattern text) =>
    text is String ? find.text(text) : find.textContaining(text);

/// Writes among the surprises of the server what the app could not explain,
/// unless the test wants the server to fail: the screens only tell that
/// something went wrong, and a journey may look elsewhere.
final class _UnexplainedFailures extends ProviderObserver {
  const new(this._server);

  final FakeSupabase _server;

  static Object? _failureIn(Object? value) => switch (value) {
    SyncStatus(:final failure) => failure,
    AsyncError(:final error) => error,
    _ => value,
  };

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    final failure = _failureIn(newValue);
    if (failure is UnexpectedFailure &&
        // The user left before the answer came.
        failure.error is! SessionIsOver &&
        !identical(failure, _failureIn(previousValue)) &&
        _server.failures.isEmpty) {
      _server.surprises.add('${context.provider}: $failure');
    }
  }
}

/// The whole app running against a [FakeSupabase].
class ZeniTester {
  new _(this.tester, this.server, this.pushes, DateTime now) : _now = now;

  final WidgetTester tester;
  final FakeSupabase server;
  final realtime = FakeRealtime();
  final links = FakeLinks();
  final network = FakeNetwork();
  final deviceAuth = FakeDeviceAuth();
  final crashReports = FakeCrashReports();
  final homeWidget = FakeHomeWidget();
  final documents = FakeDocuments();
  final FakePushes pushes;
  final _cache = MemoryCache();

  /// The file of the changes kept on the phone.
  final waiting = MemoryWaiting();
  final _spaces = MemorySpaceStore();
  final _flags = MemoryFlags();
  late ProviderContainer _container;

  /// The time the phone shows.
  DateTime get now => _now;
  DateTime _now;

  /// Starts the app and waits for its first sync; [locks] when its lock was
  /// turned on before, [pushes] for a phone with other notifications,
  /// [navigationBar] for the height of the one at the bottom of the phone.
  static Future<ZeniTester> start(
    WidgetTester tester, {
    FakeSupabase? server,
    bool signedIn = true,
    bool locks = false,
    FakePushes? pushes,
    Phone phone = Phone.pixel,
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    double navigationBar = 24,
  }) async {
    final fake = server ?? FakeSupabase();
    if (signedIn) {
      await fake.client.auth.setInitialSession(FakeSupabase.session());
    }
    WebViewPlatform.instance = FakeWebViews();
    final bars = FakeViewPadding(top: 56, bottom: navigationBar * 2);
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = phone.size * 2
      ..padding = bars
      ..viewPadding = bars;
    tester.platformDispatcher
      ..localesTestValue = [locale]
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = textScale;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final zeni = ZeniTester._(
      tester,
      fake,
      pushes ?? FakePushes(),
      fake.data.today.add(const Duration(hours: 10)),
    );
    zeni._flags.values[AppLock.offFlag] = !locks;
    await zeni._open();
    addTearDown(() async {
      await zeni._close();
      expect(fake.surprises, isEmpty);
    });
    return zeni;
  }

  ProviderContainer _newContainer(CacheFile cache, {WaitingFile? waiting}) =>
      ProviderContainer(
        observers: [const MistakeObserver(), _UnexplainedFailures(server)],
        overrides: [
          supabaseClientProvider.overrideWithValue(server.client),
          cacheFileProvider.overrideWithValue(cache),
          waitingFileProvider.overrideWithValue(waiting ?? this.waiting),
          googleIdTokenSourceProvider.overrideWithValue(FakeGoogle()),
          clockProvider.overrideWith((ref) => now),
          liveChangesProvider.overrideWithValue(realtime),
          selectedSpaceStoreProvider.overrideWithValue(_spaces),
          localFlagsProvider.overrideWithValue(_flags),
          externalLinksProvider.overrideWithValue(links),
          networkProvider.overrideWithValue(network),
          deviceAuthProvider.overrideWithValue(deviceAuth),
          pushesProvider.overrideWithValue(pushes),
          crashReportsProvider.overrideWithValue(crashReports),
          homeWidgetProvider.overrideWithValue(homeWidget),
          documentsProvider.overrideWithValue(documents),
          appVersionProvider.overrideWithValue(const AsyncData('1.2.0 (42)')),
        ],
      );

  Future<void> _open() async {
    _container = _newContainer(_cache);
    await tester.pumpWidget(
      UncontrolledProviderScope(container: _container, child: const ZeniApp()),
    );
    await settle();
  }

  Future<void> _close() async {
    // Unmount first: the screens' streams close before the database does.
    await tester.pumpWidget(const SizedBox());
    _container.dispose();
    homeWidget.close();
    await tester.pump(const Duration(seconds: 2));
  }

  /// Waits until nothing moves and nothing is on its way any more.
  Future<void> settle() async {
    var quiet = 0;
    for (var i = 0; i < 300; i++) {
      await turn(const Duration(milliseconds: 100));
      quiet = tester.binding.hasScheduledFrame ? 0 : quiet + 1;
      if (quiet == 3) return;
    }
    fail('The app is still moving after 30 seconds:\n$_shown');
  }

  /// Shows the next frame, [time] later, with what drift has answered.
  ///
  /// `pump` is not enough: a drift stream only answers, and closes, in a real
  /// turn of the event loop, that fake time never gives.
  Future<void> turn(Duration time) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump(time);
  }

  /// Lets [time] go by without touching anything.
  Future<void> wait(Duration time) async {
    await tester.pump(time);
    await settle();
  }

  // -- Looking -------------------------------------------------------------

  /// Checks that [text] shows, scrolling to it if needed.
  Future<void> see(Pattern text) => scrollTo(showing(text));

  /// Checks that nothing on the screen shows [text].
  void dontSee(Pattern text) => expect(showing(text), findsNothing);

  /// Every text on the screen, to tell what a failed test saw.
  String get _shown => find
      .byType(RichText)
      .evaluate()
      .map((element) => (element.widget as RichText).text.toPlainText())
      .where((text) => text.trim().length > 1)
      .join('\n');

  /// Compares the screen with `goldens/<name>.png`.
  Future<void> screenshot(String name) =>
      expectLater(find.byType(ZeniApp), matchesGoldenFile('goldens/$name.png'));

  // -- Touching ------------------------------------------------------------

  /// Scrolls the front page or sheet until [finder] shows.
  Future<void> scrollTo(Finder finder) async {
    if (await _bringToView(finder)) return;
    final lists = find
        .byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
        )
        .hitTestable();
    // Not the lists that only lay out rows inside the page.
    final position = tester
        .stateList<ScrollableState>(lists)
        .map((list) => list.position)
        .where((position) => position.maxScrollExtent > 0)
        .lastOrNull;
    if (position != null) {
      // From the top down, as a reader does.
      for (
        var offset = position.minScrollExtent;
        offset < position.maxScrollExtent + position.viewportDimension;
        offset += position.viewportDimension * 0.6
      ) {
        position.jumpTo(offset.clamp(0, position.maxScrollExtent));
        await tester.pump();
        if (await _bringToView(finder)) return;
      }
    }
    fail('No ${finder.describeMatch(Plurality.one)} on the screen:\n$_shown');
  }

  Future<bool> _bringToView(Finder finder) async {
    if (finder.hitTestable().evaluate().isNotEmpty) return true;
    if (finder.evaluate().isEmpty) return false;
    await Scrollable.ensureVisible(
      tester.element(finder.first),
      // Away from the bars at the top and at the bottom.
      alignment: 0.5,
    );
    await settle();
    return finder.hitTestable().evaluate().isNotEmpty;
  }

  /// Taps what shows [text], scrolling to it if needed.
  Future<void> tap(Pattern text) => tapOn(showing(text));

  /// Taps the button whose only text is its [tooltip].
  Future<void> tapIcon(String tooltip) => tapOn(find.byTooltip(tooltip));

  /// Taps [finder], scrolling to it if needed.
  Future<void> tapOn(Finder finder) async {
    await scrollTo(finder);
    await tester.tap(finder.hitTestable().first);
    await settle();
  }

  /// Drags [finder] by [offset], as a finger does.
  Future<void> drag(Finder finder, Offset offset) async {
    await scrollTo(finder);
    final finger = await tester.startGesture(
      tester.getCenter(finder.hitTestable().first),
    );
    const steps = 10;
    for (var i = 0; i < steps; i++) {
      await finger.moveBy(offset / steps.toDouble());
      await tester.pump(const Duration(milliseconds: 30));
    }
    await finger.up();
    await settle();
  }

  /// Opens the tab called [label].
  Future<void> openTab(String label) => tapOn(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );

  /// Types [text] in the field labelled, or hinting, [label].
  Future<void> type(String label, String text) async {
    final field = find.widgetWithText(TextField, label);
    await scrollTo(field);
    await tester.enterText(field.first, text);
    await settle();
  }

  /// Goes back, as the system gesture does.
  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  /// Leaves the app for [time], then comes back to it; with [focus] off, the
  /// app comes back beside another one that has the keys, as in a split
  /// screen.
  Future<void> leaveFor(Duration time, {bool focus = true}) async {
    leave();
    _now = _now.add(time);
    await comeBack(focus: focus);
  }

  /// Another app takes the screen.
  void leave() => const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ].forEach(tester.binding.handleAppLifecycleStateChanged);

  /// The app shows again, in front unless it has no [focus].
  Future<void> comeBack({bool focus = true}) async {
    const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    if (focus) await takeFocus();
    await settle();
  }

  /// The app gets the keys: it is in front, alone or touched in its half of a
  /// split screen.
  Future<void> takeFocus() async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
  }

  /// Closes the app and opens it again [after] some time, on the same phone;
  /// [locks] turns the lock of the app on or off meanwhile, and [closed] is
  /// what happens then.
  Future<void> relaunch({
    Duration after = Duration.zero,
    bool? locks,
    VoidCallback? closed,
  }) async {
    await _close();
    _now = _now.add(after);
    if (locks != null) _flags.values[AppLock.offFlag] = !locks;
    closed?.call();
    await _open();
  }

  /// Waits until the widget of the home screen shows what the app knows.
  Future<void> updateWidget() async {
    for (var i = 0; i < 20; i++) {
      await turn(const Duration(milliseconds: 100));
    }
    await settle();
  }

  /// Closes the app and, [after] some time, has Android wake Dart up without
  /// it, to bring news to the widget of the home screen.
  Future<void> closeForWidget({Duration after = Duration.zero}) async {
    await _close();
    await bringWidgetNews(after: after);
  }

  /// The same again, once the app is closed.
  Future<void> bringWidgetNews({Duration after = Duration.zero}) async {
    _now = _now.add(after);
    // As the entry point of the widget does: it sends nothing.
    final container = _newContainer(
      CacheInMemory(),
      waiting: WaitingInMemory(),
    );
    await tester.runAsync(() => bringNews(container));
    container.dispose();
    await tester.pump(const Duration(seconds: 2));
  }

  /// Opens the keyboard of the phone, [height] high, or closes it with 0.
  Future<void> showKeyboard([double height = 320]) async {
    tester.view.viewInsets = FakeViewPadding(bottom: height * 2);
    addTearDown(tester.view.resetViewInsets);
    await settle();
  }

  /// Leaves the network: the phone knows it, and the server is out of reach.
  Future<void> loseNetwork() => _connect(connected: false);

  /// Joins a network again.
  Future<void> findNetwork() => _connect(connected: true);

  Future<void> _connect({required bool connected}) async {
    server.offline = !connected;
    pushes.isReachable = connected;
    network.change(connected: connected);
    await settle();
  }

  /// Opens [location] as Android does with an App Link.
  Future<void> openLink(String location) async {
    await sendLink(location);
    await settle();
  }

  /// Opens [location], and leaves no time to see it.
  Future<void> sendLink(String location) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/navigation',
        const JSONMethodCodec().encodeMethodCall(
          MethodCall('pushRouteInformation', <String, Object?>{
            'location': location,
            'state': null,
          }),
        ),
        (_) {},
      );
}

const _animalsPackage = 'material_design_icons_flutter';

/// Loads the fonts of a real phone, so that texts have their real size and
/// the screenshots can be read.
Future<void> loadPhoneFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  final folder = '$root/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('$folder/$file').readAsBytesSync();
      loader.addFont(Future.syncValue(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }

  await load('Roboto', [
    for (final weight in ['Light', 'Regular', 'Medium', 'Bold', 'Black'])
      'Roboto-$weight.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
  // The animals of the categories come from a package.
  final packages = jsonDecode(
    File('.dart_tool/package_config.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final animals = (packages['packages'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((package) => package['name'] == _animalsPackage);
  final font = Uri.parse(
    '${animals['rootUri']}/lib/fonts/materialdesignicons-webfont.ttf',
  );
  final loader = FontLoader('packages/$_animalsPackage/Material Design Icons')
    ..addFont(
      Future.syncValue(
        ByteData.sublistView(File.fromUri(font).readAsBytesSync()),
      ),
    );
  await loader.load();
}
