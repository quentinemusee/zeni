import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'crash_reports.g.dart';

/// What becomes of the reports of crashes.
enum CrashReportStatus {
  /// This version of the app has nowhere to send them.
  unavailable,

  /// They stay on the phone.
  off,

  /// They stay on the phone, and there is one: something went wrong before the
  /// app was started this time.
  waiting,

  /// They are sent the next time the app starts.
  on,
}

/// The reports of what goes wrong in the app, through the channel of
/// `CrashReports.kt`: they leave the phone once its user agreed.
class CrashReports {
  /// Creates the bridge.
  const new();

  static const _channel = MethodChannel('zeni/crash_reports');

  /// A line of a stack trace, such as `#0 Class.method (package:a/b.dart:1:2)`.
  static final _frame = RegExp(
    r'^#\d+ +(.+) \((.+?)(?::(\d+))?(?::\d+)?\)$',
    multiLine: true,
  );

  /// Whether the reports are sent.
  Future<CrashReportStatus> status() async => _statusOf(await _call('status'));

  /// Sends the reports from now on, those that wait first, or deletes them.
  /// Returns what becomes of them.
  Future<CrashReportStatus> turn({required bool on}) async =>
      _statusOf(await _call('turn', on));

  /// Records whatever nothing catches from now on.
  void watch() {
    final told = <String>{};
    void tell(Object error, StackTrace stack) {
      // An error that comes back at each frame would push the others out.
      if (told.add('${error.runtimeType} $stack')) {
        unawaited(record(error, stack));
      }
    }

    final onFlutterError = FlutterError.onError;
    FlutterError.onError = (details) {
      onFlutterError?.call(details);
      if (!details.silent) {
        tell(details.exception, details.stack ?? StackTrace.empty);
      }
    };
    final dispatcher = PlatformDispatcher.instance;
    final onError = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      tell(error, stack);
      return onError?.call(error, stack) ?? false;
    };
  }

  /// Records the type of [error] and its place in the code. Never its text: it
  /// may quote a label or an amount.
  Future<void> record(Object error, StackTrace stack) => _call('record', {
    // The name is the whole point: it stays readable, see proguard-rules.pro.
    'type': error.runtimeType.toString(),
    'trace': [
      for (final frame in _frame.allMatches('$stack'))
        _placeOf(frame[1]!, file: frame[2]!, line: int.parse(frame[3] ?? '0')),
    ],
  });

  static Map<String, Object> _placeOf(
    String member, {
    required String file,
    required int line,
  }) {
    final dot = member.indexOf('.');
    return {
      'class': dot < 0 ? '' : member.substring(0, dot),
      'method': member.substring(dot + 1),
      'file': file,
      'line': line,
    };
  }

  static CrashReportStatus _statusOf(String? name) =>
      CrashReportStatus.values.asNameMap()[name] ??
      CrashReportStatus.unavailable;

  static Future<String?> _call(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<String>(method, arguments);
    } on Exception {
      return null;
    }
  }
}

@Riverpod(keepAlive: true)
CrashReports crashReports(Ref ref) => const CrashReports();
