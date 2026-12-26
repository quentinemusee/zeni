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
      expect(
        await const Network().isConnected(),
        connected,
        reason: '$networks',
      );
    }
  });

  test('believes in a network when it cannot tell', () async {
    phone.setMockMethodCallHandler(
      questions,
      (_) => throw PlatformException(code: 'unavailable'),
    );
    expect(await const Network().isConnected(), isTrue);
  });

  test('tells what changes, not how things are at first', () async {
    phone.setMockStreamHandler(
      news,
      MockStreamHandler.inline(
        onListen: (_, events) => [
          ['wifi'],
          ['none'],
          ['mobile'],
        ].forEach(events.success),
      ),
    );
    expect(await const Network().changes().take(2).toList(), [false, true]);
  });
}
