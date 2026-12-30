import 'package:flutter/services.dart';
import 'package:meta/meta.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

part 'external_links.g.dart';

/// An installed app that claims a web link (an Android App Link).
@immutable
final class LinkApp {
  /// Creates the app.
  const new({required this.package, required this.label});

  /// The Android package name.
  final String package;

  /// The name shown to the user.
  final String label;

  @override
  bool operator ==(Object other) =>
      other is LinkApp && other.package == package && other.label == label;

  @override
  int get hashCode => Object.hash(package, label);
}

/// What happened when a link was opened outside the app.
sealed class LinkOpening {
  const new();
}

/// The link opened (in the default browser when asked and no app claiming
/// it was seen).
final class LinkOpened extends LinkOpening {
  /// Creates the outcome.
  const new();
}

/// The web page opened in the default browser, and an app other than a
/// browser was seen claiming it.
final class LinkOpenedInBrowser extends LinkOpening {
  /// Creates the outcome.
  const new(this.claimedBy);

  /// The app that claims the link.
  final LinkApp claimedBy;
}

/// Nothing could open the link.
final class LinkNotOpened extends LinkOpening {
  /// Creates the outcome.
  const new();
}

/// Opens links outside the app through the `zeni/external_links` channel of
/// `MainActivity`; falls back to `url_launcher` where the channel does not
/// exist.
class ExternalLinks {
  /// Creates the bridge on [channel].
  const new([this.channel = const MethodChannel('zeni/external_links')]);

  /// The platform channel.
  final MethodChannel channel;

  /// Opens [url] in its usual app, or with [inBrowser] (web pages only) in
  /// the default browser, so no app claiming it can take it over.
  Future<LinkOpening> open(Uri url, {required bool inBrowser}) async {
    try {
      final result = await channel.invokeMapMethod<String, String>('open', {
        'url': url.toString(),
        'inBrowser': inBrowser,
      });
      return switch (result) {
        null => const LinkOpened(),
        {'package': final String package, 'label': final String label} =>
          LinkOpenedInBrowser(LinkApp(package: package, label: label)),
        _ => const LinkNotOpened(),
      };
    } on MissingPluginException {
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      return opened ? const LinkOpened() : const LinkNotOpened();
    } on PlatformException {
      return const LinkNotOpened();
    }
  }

  /// Hands [link] over to the app the user chooses, a messenger for example.
  Future<void> share(String link) =>
      SharePlus.instance.share(ShareParams(text: link));

  /// Puts [link] on the clipboard for the user to paste, marked as sensitive:
  /// Android does not show it in the preview of what was copied. For a link
  /// that opens something to who holds it, an invitation for example.
  Future<void> copySecret(String link) async {
    try {
      await channel.invokeMethod<void>('copySecret', link);
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: link));
    } on PlatformException {
      // Nothing was copied: the link stays on the screen, to select.
    }
  }

  /// Opens the "Open by default" settings of [app] (its app details on
  /// Android 11 and older). Returns whether a settings screen opened.
  Future<bool> openOpenByDefault(LinkApp app) async {
    try {
      return await channel.invokeMethod<bool>(
            'openOpenByDefault',
            app.package,
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// The device's external links bridge.
@riverpod
ExternalLinks externalLinks(Ref ref) => const ExternalLinks();
