import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'android_app_settings.g.dart';

/// Other apps installed on the device and their system settings, through the
/// `zeni/app_settings` channel of `MainActivity`.
///
/// Every call answers `false` where the channel does not exist (tests, other
/// platforms) or fails.
class AndroidAppSettings {
  /// Creates the bridge on [channel].
  const new([this.channel = const MethodChannel('zeni/app_settings')]);

  /// The platform channel.
  final MethodChannel channel;

  /// Whether the app [package] is installed (it must be listed in the
  /// `<queries>` of the manifest).
  Future<bool> isInstalled(String package) => _call('isInstalled', package);

  /// Opens the "Open by default" settings of [package] (its app details on
  /// Android 11 and older). Returns whether a settings screen opened.
  Future<bool> openOpenByDefault(String package) =>
      _call('openOpenByDefault', package);

  Future<bool> _call(String method, String package) async {
    try {
      return await channel.invokeMethod<bool>(method, package) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// The device's app settings bridge.
@riverpod
AndroidAppSettings androidAppSettings(Ref ref) => const AndroidAppSettings();
