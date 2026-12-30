import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/uptime.dart';

/// How long the phone has been on, as `Phone.kt` tells it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/uptime');

  tearDown(() => phone.setMockMethodCallHandler(channel, null));

  test('tells the time since the phone started', () async {
    phone.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'sinceBoot');
      return 5400000;
    });
    expect(await const Uptime().sinceBoot(), const Duration(minutes: 90));
  });

  test('tells nothing when the phone does not', () async {
    expect(await const Uptime().sinceBoot(), isNull);
    phone.setMockMethodCallHandler(channel, (_) async => null);
    expect(await const Uptime().sinceBoot(), isNull);
    phone.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'no'),
    );
    expect(await const Uptime().sinceBoot(), isNull);
  });
}
