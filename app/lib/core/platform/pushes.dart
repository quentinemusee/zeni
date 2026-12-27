import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'pushes.g.dart';

/// Whether the phone shows the notifications of the app.
enum PushStatus {
  /// This version of the app cannot receive any.
  unavailable,

  /// The user has not allowed them yet, or has turned them off.
  off,

  /// They show.
  on,
}

/// The notifications the phone receives while the app is closed, through the
/// channels of `Pushes.kt`.
class Pushes {
  /// Creates the bridge.
  const new();

  static const _channel = MethodChannel('zeni/pushes');
  static const _opened = EventChannel('zeni/pushes/opened');

  /// Whether the notifications show.
  Future<PushStatus> status() => _status('status');

  /// Asks the user to let them show: the question of Android or, when it does
  /// not ask it any more, its settings. Returns whether they show, once the
  /// user has answered.
  Future<PushStatus> ask() => _status('ask');

  Future<PushStatus> _status(String method) async =>
      PushStatus.values.asNameMap()[await _call<String>(method)] ??
      PushStatus.unavailable;

  /// Starts receiving notifications, that the settings of Android call [name]
  /// and describe with [description]. Returns the address to send them to, or
  /// null when it did not work.
  Future<String?> register({
    required String name,
    required String description,
  }) => _call('register', {'name': name, 'description': description});

  /// Stops receiving notifications. Returns whether it worked.
  Future<bool> unregister() async => await _call<bool>('unregister') ?? false;

  /// Takes the notifications out of the status bar.
  Future<void> clear() => _call('clear');

  /// The notifications the user taps, by id; the one that opened the app comes
  /// first.
  Stream<String> opened() => _opened.receiveBroadcastStream().cast();

  static Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on Exception {
      return null;
    }
  }
}

@Riverpod(keepAlive: true)
Pushes pushes(Ref ref) => const Pushes();
