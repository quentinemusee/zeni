import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:zeni/app/app.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';

import 'demo_household.dart';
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

/// Signs Camille in without Google.
class FakeAuth implements AuthRepository {
  new(this._database, {required bool signedIn})
    : currentUserId = signedIn ? DemoHousehold.me : null;

  final AppDatabase _database;
  final _changes = StreamController<String?>.broadcast();

  @override
  String? currentUserId;

  @override
  Stream<String?> watchUserId() async* {
    yield currentUserId;
    yield* _changes.stream;
  }

  @override
  Future<Result<void, Failure>> signInWithGoogle() async {
    _changes.add(currentUserId = DemoHousehold.me);
    return const Ok(null);
  }

  @override
  Future<Result<void, Failure>> signOut() async {
    await _database.clearAll();
    _changes.add(currentUserId = null);
    return const Ok(null);
  }
}

/// What shows [text]: the whole text of a widget when it is a [String],
/// else a part of it.
Finder showing(Pattern text) =>
    text is String ? find.text(text) : find.textContaining(text);

/// The whole app running against a [FakeSupabase].
class ZeniTester {
  new _(this.tester, this.server, this.auth, DateTime now) : _now = now;

  final WidgetTester tester;
  final FakeSupabase server;
  final FakeAuth auth;
  final realtime = FakeRealtime();
  final links = FakeLinks();

  /// The time the phone shows.
  DateTime get now => _now;
  DateTime _now;

  /// Starts the app and waits for its first sync.
  static Future<ZeniTester> start(
    WidgetTester tester, {
    FakeSupabase? server,
    bool signedIn = true,
    Phone phone = Phone.pixel,
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    final fake = server ?? FakeSupabase();
    final database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    WebViewPlatform.instance = FakeWebViews();
    tester.view
      ..devicePixelRatio = 2
      ..physicalSize = phone.size * 2
      ..padding = const FakeViewPadding(top: 56, bottom: 48)
      ..viewPadding = const FakeViewPadding(top: 56, bottom: 48);
    tester.platformDispatcher
      ..localesTestValue = [locale]
      ..platformBrightnessTestValue = brightness
      ..textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final zeni = ZeniTester._(
      tester,
      fake,
      FakeAuth(database, signedIn: signedIn),
      fake.data.today.add(const Duration(hours: 10)),
    );
    final container = ProviderContainer(
      overrides: [
        supabaseClientProvider.overrideWithValue(fake.client),
        appDatabaseProvider.overrideWithValue(database),
        authRepositoryProvider.overrideWithValue(zeni.auth),
        clockProvider.overrideWith((ref) => zeni.now),
        sharingRealtimeProvider.overrideWithValue(zeni.realtime),
        selectedSpaceStoreProvider.overrideWithValue(MemorySpaceStore()),
        localFlagsProvider.overrideWithValue(MemoryFlags()),
        externalLinksProvider.overrideWithValue(zeni.links),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const ZeniApp()),
    );
    addTearDown(() async {
      // Unmount first: the screens' streams close before the database does.
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await tester.pump(const Duration(seconds: 2));
      await database.close();
      expect(fake.surprises, isEmpty);
    });
    await zeni.settle();
    return zeni;
  }

  /// Waits until nothing moves and nothing is on its way any more.
  ///
  /// `pumpAndSettle` is not enough: closing a drift stream only completes in
  /// a real turn of the event loop, that fake time never gives.
  Future<void> settle() async {
    var quiet = 0;
    for (var i = 0; i < 300; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 100));
      quiet = tester.binding.hasScheduledFrame ? 0 : quiet + 1;
      if (quiet == 3) return;
    }
    fail('The app is still moving after 30 seconds:\n$_shown');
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

  /// Leaves the app for [time], then comes back to it.
  Future<void> leaveFor(Duration time) async {
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    away.forEach(tester.binding.handleAppLifecycleStateChanged);
    _now = _now.add(time);
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];
    back.forEach(tester.binding.handleAppLifecycleStateChanged);
    await settle();
  }

  /// Opens [location] as Android does with an App Link.
  Future<void> openLink(String location) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(
        MethodCall('pushRouteInformation', <String, Object?>{
          'location': location,
          'state': null,
        }),
      ),
      (_) {},
    );
    await settle();
  }
}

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
}
