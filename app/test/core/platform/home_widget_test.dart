import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/home_widget.dart';

/// The widget of the home screen, as `HomeWidget.kt` handles it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/home_widget');
  const taps = EventChannel('zeni/home_widget/opened');
  const widget = HomeWidget();
  final calls = <MethodCall>[];

  /// Android answers [value] to everything.
  void answer(Object? value) =>
      phone.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return value;
      });

  setUp(calls.clear);
  tearDown(() {
    channel.setMethodCallHandler(null);
    phone
      ..setMockMethodCallHandler(channel, null)
      ..setMockStreamHandler(taps, null);
  });

  test('is put on the home screen, or not', () async {
    for (final value in [true, false]) {
      answer(value);
      expect(await widget.isPlaced(), value);
      expect(await widget.add(), value);
    }
    expect(calls.map((call) => call.method).toSet(), {'isPlaced', 'add'});
  });

  test('shows what the app gives it', () async {
    answer(null);
    await widget.show('{"message":"Hello"}');
    await widget.done();
    expect(calls.first.arguments, '{"message":"Hello"}');
    expect(calls.map((call) => call.method), ['show', 'done']);
  });

  test('does without a home screen', () async {
    Future<void> expectNothing() async {
      expect(await widget.isPlaced(), isFalse);
      expect(await widget.add(), isFalse);
      await widget.show('');
      await widget.done();
    }

    await expectNothing();
    phone.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'error'),
    );
    await expectNothing();
  });

  test('asks for news', () async {
    Future<ByteData?> call(String method) async {
      ByteData? answer;
      await phone.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method)),
        (reply) => answer = reply,
      );
      return answer;
    }

    var asked = 0;
    widget.onRefresh(() async => asked++);
    final answer = await call('refresh');
    expect(asked, 1);
    // Android waits for the answer before it lets the app rest.
    expect(channel.codec.decodeEnvelope(answer!), isNull);
    expect(await call('unknown'), isNull);
    expect(asked, 1);
  });

  test('tells what is touched', () async {
    late MockStreamHandlerEventSink android;
    phone.setMockStreamHandler(
      taps,
      MockStreamHandler.inline(onListen: (_, sink) => android = sink),
    );
    final opened = <(String?, String?)>[];
    final listening = widget.opened().listen(
      (tap) => opened.add((tap.spaceId, tap.budgetId)),
    );
    await pumpEventQueue();
    android
      ..success({'space': 'home', 'budget': 'groceries'})
      ..success(<String, String>{});
    await pumpEventQueue();
    expect(opened, [('home', 'groceries'), (null, null)]);
    await listening.cancel();
  });
}
