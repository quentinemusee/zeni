import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'uptime.g.dart';

/// How long the phone has been on, sleep included, through the `zeni/uptime`
/// channel of `Phone.kt`. Unlike its clock, nobody can set it: it measures
/// what must not be cheated.
class Uptime {
  /// Creates the bridge.
  const new();

  static const _channel = MethodChannel('zeni/uptime');

  /// The time since the phone started; null when it does not tell.
  Future<Duration?> sinceBoot() async {
    try {
      final milliseconds = await _channel.invokeMethod<int>('sinceBoot');
      return milliseconds == null ? null : Duration(milliseconds: milliseconds);
    } on Exception {
      return null;
    }
  }
}

@Riverpod(keepAlive: true)
Uptime uptime(Ref ref) => const Uptime();
