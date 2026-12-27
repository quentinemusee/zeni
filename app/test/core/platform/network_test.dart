import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/network.dart';

/// What Android tells about the network, as the plugin passes it on.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const questions = MethodChannel('dev.fluttercommunity.plus/connectivity');
  const news = EventChannel('dev.fluttercommunity.plus/connectivity_status');

  tearDown(() {
    phone
      ..setMockMethodCallHandler(questions, null)
      ..setMockStreamHandler(news, null);
  });

  test('knows whether the phone has a network', () async {
    for (final (networks, connected) in [
      (['wifi'], true),
      (['mobile', 'vpn'], true),
      (['none'], false),
    ]) {
      phone.setMockMethodCallHandler(questions, (_) async => networks);
      expect(await Network().isConnected(), connected, reason: '$networks');
    }
  });

  test('believes in a network when it cannot tell', () async {
    phone.setMockMethodCallHandler(
      questions,
      (_) => throw PlatformException(code: 'unavailable'),
    );
    expect(await Network().isConnected(), isTrue);
  });

  test('tells what changes, not how things are at first', () async {
    late MockStreamHandlerEventSink android;
    phone.setMockStreamHandler(
      news,
      MockStreamHandler.inline(
        onListen: (_, events) => (android = events).success(['wifi']),
      ),
    );
    final network = Network();
    final first = <bool>[];
    final late = <bool>[];
    final listening = network.changes().listen(first.add);
    await pumpEventQueue();
    // As the tabs do after a sign-in: they must not miss the first change.
    final listeningLater = network.changes().listen(late.add);
    await pumpEventQueue();
    android.success(['none']);
    await pumpEventQueue();
    expect(first, [false]);
    expect(late, [false]);

    // Nobody listens for a while, then someone does again.
    await listening.cancel();
    await listeningLater.cancel();
    final last = <bool>[];
    final listeningAgain = network.changes().listen(last.add);
    android.success(['wifi']);
    await pumpEventQueue();
    expect(last, [true]);
    await listeningAgain.cancel();
  });
}
