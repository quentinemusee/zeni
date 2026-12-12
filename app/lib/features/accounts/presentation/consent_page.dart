import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/external_links.dart';

/// The bank consent: the provider's pages run in a web view, and the first
/// page outside the provider's host (the bank's, or the return link) is
/// handed to the system. When an installed app claims the bank page, it
/// opens in the browser so that app cannot take it over.
class ConsentPage extends ConsumerStatefulWidget {
  /// Creates the page for the provider's consent [url].
  const new({required this.url, super.key});

  /// The provider's consent page.
  final Uri url;

  @override
  ConsumerState<ConsentPage> createState() => _ConsentPageState();
}

class _ConsentPageState extends ConsumerState<ConsentPage> {
  late final WebViewController _web;
  late String _host = widget.url.host;
  double _progress = 0;
  bool _handingOff = false;
  LinkOpening? _opening;

  @override
  void initState() {
    super.initState();
    _web = WebViewController();
    unawaited(_load());
  }

  Future<void> _load() async {
    await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _web.setNavigationDelegate(
      NavigationDelegate(
        onNavigationRequest: (request) {
          if (!request.isMainFrame) return NavigationDecision.navigate;
          final target = Uri.tryParse(request.url);
          if (target == null || _isProvider(target)) {
            return NavigationDecision.navigate;
          }
          unawaited(_handOff(target));
          return NavigationDecision.prevent;
        },
        // Some navigations (form posts) skip onNavigationRequest.
        onPageStarted: (url) {
          final target = Uri.tryParse(url);
          if (target == null || !mounted) return;
          if (_isProvider(target)) {
            setState(() => _host = target.host);
          } else {
            unawaited(_handOff(target));
          }
        },
        onProgress: (progress) {
          if (mounted) setState(() => _progress = progress / 100);
        },
      ),
    );
    await _web.loadRequest(widget.url);
  }

  bool _isProvider(Uri target) =>
      (target.scheme == 'https' || target.scheme == 'http') &&
      target.host == widget.url.host;

  Future<void> _handOff(Uri target) async {
    if (_handingOff) return;
    setState(() => _handingOff = true);
    final opening = await ref.read(externalLinksProvider).open(target);
    if (mounted) setState(() => _opening = opening);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final opening = _opening;
    return Scaffold(
      appBar: AppBar(
        leading: const CloseButton(),
        title: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.lock_outline),
          title: Text(l10n.consentTitle),
          subtitle: Text(_host),
        ),
        bottom: _progress < 1 && !_handingOff
            ? PreferredSize(
                preferredSize: const Size.fromHeight(4),
                child: LinearProgressIndicator(value: _progress),
              )
            : null,
      ),
      body: switch (opening) {
        null when _handingOff => const Center(
          child: CircularProgressIndicator(),
        ),
        null => WebViewWidget(controller: _web),
        _ => ConsentHandoffView(
          opening: opening,
          onOpenSettings: (app) =>
              ref.read(externalLinksProvider).openOpenByDefault(app),
        ),
      },
    );
  }
}

/// Shown once the bank page has left the app: what to expect, and how to
/// stop an app that claims the page from taking it over.
class ConsentHandoffView extends StatelessWidget {
  /// Creates the view.
  const new({required this.opening, required this.onOpenSettings, super.key});

  /// How the bank page was opened.
  final LinkOpening opening;

  /// Opens the "Open by default" settings of an app.
  final ValueChanged<LinkApp> onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (opening is LinkNotOpened)
          Text(l10n.consentNotOpened, style: theme.textTheme.titleMedium)
        else ...[
          Text(
            l10n.consentContinueInBrowser,
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(l10n.consentWaiting, style: theme.textTheme.bodyLarge),
        ],
        if (opening case LinkOpenedInBrowser(:final claimedBy)) ...[
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.consentAppClaimsLink(claimedBy.label)),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => onOpenSettings(claimedBy),
                    icon: const Icon(Icons.settings_outlined),
                    label: Text(l10n.consentOpenAppSettings),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text(l10n.close),
          ),
        ),
      ],
    );
  }
}
