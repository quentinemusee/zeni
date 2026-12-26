import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/features/sharing/data/sharing_realtime.dart';
import 'package:zeni/features/spaces/data/selected_space_store.dart';

/// Lets a test play the other members' changes.
class FakeRealtime implements SharingRealtime {
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<void> changes() => _changes.stream;

  /// Another member changed something.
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

  @override
  MethodChannel get channel => throw UnimplementedError();

  @override
  Future<LinkOpening> open(Uri url, {required bool inBrowser}) async {
    opened.add((url: url, inBrowser: inBrowser));
    return const LinkOpened();
  }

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
