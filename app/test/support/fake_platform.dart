import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show DatabaseConnection, GeneratedDatabase;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/core/database/waiting_database.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/platform/uptime.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/live_changes.dart';
import 'package:zeni/features/auth/data/google_id_token_source.dart';
import 'package:zeni/features/spaces/data/selected_space_store.dart';

/// Signs in with the only Google account of the phone.
class FakeGoogle implements GoogleIdTokenSource {
  @override
  Future<GoogleIdToken> obtain() async => (idToken: 'token', rawNonce: 'nonce');

  @override
  Future<void> signOut() async {}
}

/// Keeps the cache of a user in memory from one launch of the app to the
/// next, until it is deleted.
class MemoryCache implements CacheFile {
  final _files = <String, Database>{};

  @override
  DatabaseConnection open(String userId, {required int version}) =>
      DatabaseConnection(
        NativeDatabase.opened(
          _files[userId] ??= sqlite3.openInMemory(),
          closeUnderlyingOnClose: false,
        ),
        closeStreamsSynchronously: true,
      );

  @override
  Future<void> close(GeneratedDatabase database) => database.close();

  @override
  Future<void> delete() async => _files.clear();
}

/// The file of the changes kept on the phone, in memory: it belongs to one
/// user and only exists while something waits, as the real one.
class MemoryWaiting implements WaitingFile {
  Database? _file;
  String? _owner;
  bool _lost = false;

  /// Whether the file holds changes.
  bool get exists => _file != null && !_isEmpty;

  bool get _isEmpty {
    final file = _file!;
    return file
            .select(
              "select 1 from sqlite_master where name = 'waiting_changes'",
            )
            .isEmpty ||
        file.select('select 1 from waiting_changes').isEmpty;
  }

  /// The phone no longer gives the key of the file: what it holds cannot be
  /// read any more.
  void loseKey() => _owner = null;

  @override
  DatabaseConnection open(String userId) {
    if (_file != null && _owner != userId) {
      // Nobody's: work is lost. Someone else's goes in silence.
      _lost = _owner == null;
      _drop();
    }
    _owner = userId;
    return DatabaseConnection(
      NativeDatabase.opened(
        _file ??= sqlite3.openInMemory(),
        closeUnderlyingOnClose: false,
      ),
      closeStreamsSynchronously: true,
    );
  }

  @override
  Future<void> close(WaitingDatabase database) async {
    await database.close();
    if (_file != null && _isEmpty) _drop();
  }

  @override
  Future<void> delete() async => _drop();

  @override
  Future<bool> takeLost() async {
    final lost = _lost;
    _lost = false;
    return lost;
  }

  @override
  Future<bool> lasts() async => true;

  void _drop() {
    _file?.close();
    _file = null;
    _owner = null;
  }
}

/// The network of the phone, for a test to cut and to give back.
class FakeNetwork implements Network {
  final _changes = StreamController<bool>.broadcast();
  bool _connected = true;

  @override
  Future<bool> isConnected() async => _connected;

  @override
  Stream<bool> changes() => _changes.stream;

  /// The phone leaves its network or joins one.
  void change({required bool connected}) {
    _connected = connected;
    _changes.add(connected);
  }
}

/// The screen lock of the phone, whose owner answers what the test says.
class FakeDeviceAuth implements DeviceAuth {
  /// What comes out of the next questions; null when nobody answers.
  DeviceAuthResult? answer = DeviceAuthResult.granted;

  /// The titles of the questions asked.
  final asked = <String>[];

  @override
  Future<DeviceAuthResult> ask({
    required String title,
    required String reason,
    required String cancel,
  }) {
    asked.add(title);
    final answer = this.answer;
    return answer == null
        ? Completer<DeviceAuthResult>().future
        : Future.syncValue(answer);
  }
}

/// How long the phone has been on: time goes by as the test says, whatever
/// its clock shows.
class FakeUptime implements Uptime {
  /// What the phone answers; null when it does not tell.
  Duration? now = const Duration(hours: 30);

  /// What the phone waits for before it answers, if anything.
  Future<void>? busy;

  @override
  Future<Duration?> sinceBoot() async {
    final now = this.now;
    await busy;
    return now;
  }
}

/// The notifications of the phone, as Android and Firebase handle them.
class FakePushes implements Pushes {
  final _taps = StreamController<String>.broadcast();

  /// Whether the notifications show: the user may change it in the settings
  /// of Android.
  PushStatus current = PushStatus.on;

  /// What the user answers when asked.
  PushStatus answer = PushStatus.on;

  /// How many times the user was asked.
  int questions = 0;

  /// Whether Firebase can be reached.
  bool isReachable = true;

  /// The name of the notifications in the settings of Android, once Firebase
  /// knows the phone.
  String? channel;

  /// Whether the status bar was emptied.
  bool isClear = true;

  /// The notification that opened the app, until someone listens.
  String? _tapped;

  /// The user taps the notification [id] in the status bar.
  void tap(String id) => _taps.hasListener ? _taps.add(id) : _tapped = id;

  @override
  Future<PushStatus> status() async => current;

  @override
  Future<PushStatus> ask() async {
    questions++;
    return current = answer;
  }

  @override
  Future<String?> register({
    required String name,
    required String description,
  }) async {
    if (!isReachable) return null;
    channel = name;
    return 'installation';
  }

  @override
  Future<bool> unregister() async {
    if (isReachable) channel = null;
    return isReachable;
  }

  @override
  Future<void> clear() async => isClear = true;

  @override
  Stream<String> opened() async* {
    if (_tapped case final id?) {
      _tapped = null;
      yield id;
    }
    yield* _taps.stream;
  }
}

/// The home screen of the phone, with the widget as `HomeWidget.kt` handles
/// it.
class FakeHomeWidget implements HomeWidget {
  final _taps = StreamController<WidgetTap>.broadcast();
  Future<void> Function()? _refresh;
  WidgetTap? _tapped;
  bool _isPlaced = false;

  /// Whether the phone offers to put a widget on the home screen.
  bool canAdd = true;

  /// What the app gave it to show, as long as it is on the home screen.
  String? content;

  /// How many times Android let the app go once it had news.
  int runs = 0;

  /// The user puts it on the home screen.
  void place() {
    _isPlaced = true;
    if (_refresh?.call() case final news?) unawaited(news);
  }

  /// The user takes it off the home screen.
  void remove() {
    _isPlaced = false;
    content = null;
  }

  /// The user touches it, on the budget [budgetId] of [spaceId] if any.
  void tap({String? spaceId, String? budgetId}) {
    final tap = WidgetTap(spaceId: spaceId, budgetId: budgetId);
    _taps.hasListener ? _taps.add(tap) : _tapped = tap;
  }

  /// The app is closed.
  void close() => _refresh = null;

  Map<String, dynamic> get _shown =>
      jsonDecode(content!) as Map<String, dynamic>;

  /// What it says instead of figures.
  String? get message => _shown['message'] as String?;

  /// The space a new widget shows.
  String get space => _shown['shown'] as String;

  /// What it shows on [day] about [spaceId].
  Map<String, dynamic> page(DateTime day, {String? spaceId}) {
    final spaces = (_shown['spaces'] as List).cast<Map<String, dynamic>>();
    final shown = spaces.singleWhere((s) => s['id'] == (spaceId ?? space));
    return (shown['days'] as List).cast<Map<String, dynamic>>().singleWhere(
      (page) => page['date'] == '$day'.split(' ').first,
    );
  }

  @override
  Future<bool> isPlaced() async => _isPlaced;

  @override
  Future<bool> add() async {
    if (canAdd) place();
    return canAdd;
  }

  @override
  Future<void> show(String content) async {
    if (_isPlaced) this.content = content;
  }

  @override
  void onRefresh(Future<void> Function() refresh) => _refresh = refresh;

  @override
  Future<void> done() async => runs++;

  @override
  Stream<WidgetTap> opened() async* {
    if (_tapped case final tap?) {
      _tapped = null;
      yield tap;
    }
    yield* _taps.stream;
  }
}

/// The files of the phone, and the windows of Android where the user picks one
/// or chooses where to keep another.
class FakeDocuments implements Documents {
  final _files = StreamController<PickedDocument>.broadcast();

  /// The file that opened the app, until someone listens.
  PickedDocument? _opened;

  /// What the user picks, `null` when they change their mind.
  PickedDocument? next;

  /// How saving ends.
  SaveOutcome outcome = .saved;

  /// What was saved, by the name of the document.
  final saved = <String, Map<String, Uint8List>>{};

  /// Has the user pick the file called [name], which holds [text].
  void put(String name, String text) =>
      next = ReadDocument(utf8.encode(text), name: name);

  /// Another app opens with Zeni the file called [name], which holds [text].
  void open(String name, String text) =>
      openDocument(ReadDocument(utf8.encode(text), name: name));

  /// Another app opens [file] with Zeni.
  void openDocument(PickedDocument file) =>
      _files.hasListener ? _files.add(file) : _opened = file;

  @override
  Stream<PickedDocument> opened() async* {
    if (_opened case final file?) {
      _opened = null;
      yield file;
    }
    yield* _files.stream;
  }

  @override
  Future<PickedDocument?> pick() async => next;

  @override
  Future<SaveOutcome> save(String name, Map<String, Uint8List> files) async {
    if (outcome == .saved) saved[name] = files;
    return outcome;
  }
}

/// The reports of crashes of the phone, as `CrashReports.kt` keeps or sends
/// them.
class FakeCrashReports implements CrashReports {
  /// What the user decided, null as long as they did not.
  bool? agreed;

  /// Whether Firebase knows this version of the app.
  bool isAvailable = true;

  /// How many reports wait on the phone, and how many left it.
  int waiting = 0;
  int sent = 0;

  /// Something goes wrong in the app, and it starts again.
  void crash() => agreed ?? true ? _keep() : null;

  void _keep() {
    waiting++;
    if (agreed ?? false) _send();
  }

  void _send() {
    sent += waiting;
    waiting = 0;
  }

  @override
  Future<CrashReportStatus> status() async => switch (agreed) {
    _ when !isAvailable => .unavailable,
    true => .on,
    null when waiting > 0 => .waiting,
    _ => .off,
  };

  @override
  Future<CrashReportStatus> turn({required bool on}) {
    agreed = on;
    on ? _send() : waiting = 0;
    return status();
  }

  @override
  Future<void> record(Object error, StackTrace stack) async => crash();

  @override
  void watch() => throw UnsupportedError('Tests must see what goes wrong');
}

/// Lets a test play what changes on the server without the phone.
class FakeRealtime implements LiveChanges {
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> changes() => _changes.stream;

  /// Another member changed something, or the server noticed something.
  void push() => _changes.add(null);
}

/// Remembers the space shown while the app runs.
class MemorySpaceStore implements SelectedSpaceStore {
  String? _spaceId;

  @override
  Future<String?> read() async => _spaceId;

  @override
  Future<void> write(String spaceId) async => _spaceId = spaceId;
}

/// Remembers the flags while the app runs.
class MemoryFlags implements LocalFlags {
  final values = <String, bool>{};

  @override
  Future<bool> read(String key) async => values[key] ?? false;

  @override
  Future<void> write(String key, {required bool value}) async =>
      values[key] = value;
}

/// Keeps the links the app opens in other apps.
class FakeLinks implements ExternalLinks {
  final opened = <({Uri url, bool inBrowser})>[];

  /// The links handed over to a messenger.
  final shared = <String>[];

  /// The links put on the clipboard, away from the eyes of the other apps.
  final copied = <String>[];

  /// What happens to the next links.
  LinkOpening opening = const LinkOpened();

  @override
  MethodChannel get channel => throw UnimplementedError();

  @override
  Future<LinkOpening> open(Uri url, {required bool inBrowser}) async {
    opened.add((url: url, inBrowser: inBrowser));
    return opening;
  }

  @override
  Future<void> share(String link) async => shared.add(link);

  @override
  Future<void> copySecret(String link) async => copied.add(link);

  @override
  Future<bool> openOpenByDefault(LinkApp app) async => true;
}

/// Web views in which the page of the consent provider sends the user to
/// their bank at once.
class FakeWebViews extends WebViewPlatform {
  /// The page of the bank, that must open out of the app.
  static final Uri bankPage = Uri.parse('https://bank.test/login');

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) => _FakeWebView(params);

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) => _FakeNavigation(params);

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) => _FakeWebViewWidget(params);
}

class _FakeWebView extends PlatformWebViewController {
  new(super.params) : super.implementation();

  late _FakeNavigation _navigation;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async => _navigation = handler as _FakeNavigation;

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    _navigation._started?.call('${params.uri}');
    _navigation._progress?.call(100);
    await _navigation._request?.call(
      NavigationRequest(url: '${FakeWebViews.bankPage}', isMainFrame: true),
    );
  }
}

class _FakeNavigation extends PlatformNavigationDelegate {
  new(super.params) : super.implementation();

  NavigationRequestCallback? _request;
  PageEventCallback? _started;
  ProgressCallback? _progress;

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async => _request = onNavigationRequest;

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async =>
      _started = onPageStarted;

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async =>
      _progress = onProgress;
}

class _FakeWebViewWidget extends PlatformWebViewWidget {
  new(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
