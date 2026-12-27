import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/crash_reports.dart';

/// What the phone is told of an error, for `CrashReports.kt` to keep or send.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/crash_reports');
  const reports = CrashReports();
  final calls = <MethodCall>[];

  /// Android answers [value] to everything.
  void answer(Object? value) =>
      phone.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return value;
      });

  setUp(() {
    calls.clear();
    answer(null);
  });
  tearDown(() => phone.setMockMethodCallHandler(channel, null));

  test('knows what becomes of the reports, and changes it', () async {
    for (final status in CrashReportStatus.values) {
      answer(status.name);
      expect(await reports.status(), status);
      expect(await reports.turn(on: true), status);
      expect(await reports.turn(on: false), status);
    }
    expect(calls.take(3).map((call) => (call.method, call.arguments)), [
      ('status', null),
      ('turn', true),
      ('turn', false),
    ]);
  });

  test('does without where nobody receives them', () async {
    phone.setMockMethodCallHandler(channel, null);
    expect(await reports.status(), CrashReportStatus.unavailable);
    expect(await reports.turn(on: true), CrashReportStatus.unavailable);
    await reports.record(StateError('x'), StackTrace.current);
  });

  test('tells the kind of error and its place, never its text', () async {
    try {
      int.parse('Rent of Camille, 1 234,56 €');
    } on FormatException catch (error, stack) {
      expect('$error', contains('1 234,56 €'));
      await reports.record(error, stack);
    }
    final call = calls.single;
    expect(call.method, 'record');
    final arguments = call.arguments as Map<Object?, Object?>;
    expect(arguments['type'], 'FormatException');
    final trace = arguments['trace']! as List<Object?>;
    expect(trace.first, {
      'class': 'int',
      'method': '_handleFormatError',
      'file': 'dart:core-patch/integers_patch.dart',
      'line': isPositive,
    });
    expect(
      trace,
      contains(
        allOf(
          containsPair('class', 'main'),
          containsPair('file', endsWith('crash_reports_test.dart')),
        ),
      ),
    );
    for (final secret in ['Rent', 'Camille', '234', '€']) {
      expect('${call.arguments}', isNot(contains(secret)));
    }
  });

  test('only takes the places out of a stack', () async {
    await reports.record(
      Exception(),
      StackTrace.fromString('''
Rent of Camille: 1 234,56 €
#0      Money.parse (package:zeni/core/money/money.dart:12:3)
<asynchronous suspension>
#1      _HomeState.build.<anonymous closure> (package:zeni/home.dart:42)
#2      new Budget.of (package:zeni/budget.dart)
#3      main (package:zeni/main.dart:7:1)
#4      Rent of Camille'''),
    );
    expect((calls.single.arguments as Map<Object?, Object?>)['trace'], [
      {
        'class': 'Money',
        'method': 'parse',
        'file': 'package:zeni/core/money/money.dart',
        'line': 12,
      },
      {
        'class': '_HomeState',
        'method': 'build.<anonymous closure>',
        'file': 'package:zeni/home.dart',
        'line': 42,
      },
      {
        'class': 'new Budget',
        'method': 'of',
        'file': 'package:zeni/budget.dart',
        'line': 0,
      },
      {
        'class': '',
        'method': 'main',
        'file': 'package:zeni/main.dart',
        'line': 7,
      },
    ]);
  });

  group('once it watches', () {
    late FlutterExceptionHandler? flutterHandler;
    late bool Function(Object, StackTrace)? platformHandler;
    final seen = <Object>[];

    setUp(() {
      seen.clear();
      flutterHandler = FlutterError.onError;
      platformHandler = PlatformDispatcher.instance.onError;
      FlutterError.onError = (details) => seen.add(details.exception);
      PlatformDispatcher.instance.onError = null;
      reports.watch();
    });
    tearDown(() {
      FlutterError.onError = flutterHandler;
      PlatformDispatcher.instance.onError = platformHandler;
    });

    Object? typeOf(MethodCall call) =>
        (call.arguments as Map<Object?, Object?>)['type'];

    test('it records what nothing catches, and leaves the rest alone', () {
      final error = StateError('Rent');
      FlutterError.reportError(FlutterErrorDetails(exception: error));
      expect(seen, [error]);
      expect(
        PlatformDispatcher.instance.onError!(
          ArgumentError('Rent'),
          StackTrace.current,
        ),
        // The log of the phone tells it too.
        isFalse,
      );
      expect(calls.map(typeOf), ['StateError', 'ArgumentError']);
    });

    test('it does not record what Flutter expects, such as a picture that '
        'does not come', () {
      FlutterError.reportError(
        FlutterErrorDetails(exception: Exception(), silent: true),
      );
      expect(calls, isEmpty);
    });

    test('it records once what comes back at each frame', () {
      final stack = StackTrace.current;
      void fail(Object error) => FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack),
      );
      fail(StateError('1 234,56 €'));
      fail(StateError('1 234,57 €'));
      fail(ArgumentError('1 234,56 €'));
      expect(seen, hasLength(3));
      expect(calls.map(typeOf), ['StateError', 'ArgumentError']);
    });
  });
}
