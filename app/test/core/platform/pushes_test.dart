import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/pushes.dart';

/// The notifications of the phone, as `Pushes.kt` tells and changes them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/pushes');
  const taps = EventChannel('zeni/pushes/opened');
  const pushes = Pushes();
  final calls = <MethodCall>[];

  /// Android answers [value] to everything.
  void answer(Object? value) =>
      phone.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return value;
      });

  setUp(calls.clear);
  tearDown(() {
    phone
      ..setMockMethodCallHandler(channel, null)
      ..setMockStreamHandler(taps, null);
  });

  test('knows whether the notifications show', () async {
    for (final (name, status) in [
      ('on', PushStatus.on),
      ('off', PushStatus.off),
      ('unavailable', PushStatus.unavailable),
    ]) {
      answer(name);
      expect(await pushes.status(), status);
      expect(await pushes.ask(), status);
    }
    expect(calls.map((call) => call.method).toSet(), {'status', 'ask'});
  });

  test('gives the address of the phone', () async {
    answer('installation');
    expect(
      await pushes.register(name: 'Alerts', description: 'Budgets, banks'),
      'installation',
    );
    expect(calls.single.arguments, {
      'name': 'Alerts',
      'description': 'Budgets, banks',
    });
  });

  test('stops receiving, and empties the status bar', () async {
    answer(true);
    expect(await pushes.unregister(), isTrue);
    await pushes.clear();
    expect(calls.map((call) => call.method), ['unregister', 'clear']);
    answer(false);
    expect(await pushes.unregister(), isFalse);
  });

  test('does without notifications where there are none', () async {
    Future<void> expectNothing() async {
      expect(await pushes.status(), PushStatus.unavailable);
      expect(await pushes.ask(), PushStatus.unavailable);
      expect(await pushes.register(name: '', description: ''), isNull);
      expect(await pushes.unregister(), isFalse);
      await pushes.clear();
    }

    await expectNothing();
    phone.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'error'),
    );
    await expectNothing();
  });

  test('tells which notification is tapped', () async {
    late MockStreamHandlerEventSink android;
    phone.setMockStreamHandler(
      taps,
      MockStreamHandler.inline(onListen: (_, sink) => android = sink),
    );
    final opened = <String>[];
    final listening = pushes.opened().listen(opened.add);
    await pumpEventQueue();
    android.success('notification-1');
    await pumpEventQueue();
    expect(opened, ['notification-1']);
    await listening.cancel();
  });
}
