import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/external_links.dart';

/// What leaves the app through `MainActivity.kt`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/external_links');
  const links = ExternalLinks();
  const invitation = 'https://zeni.test/invite?t=token';

  /// What reaches the clipboard that every app reads.
  final plain = <Object?>[];

  setUp(() {
    plain.clear();
    phone.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') plain.add(call.arguments);
      return null;
    });
  });
  tearDown(() {
    phone
      ..setMockMethodCallHandler(channel, null)
      ..setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('copies a secret link through Android, marked as sensitive', () async {
    final calls = <MethodCall>[];
    phone.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    await links.copySecret(invitation);
    expect(calls.single.method, 'copySecret');
    expect(calls.single.arguments, invitation);
    expect(plain, isEmpty);
  });

  test('copies it plainly where Android has no such thing', () async {
    await links.copySecret(invitation);
    expect(plain.single, {'text': invitation});
  });

  test('copies nothing when Android refuses', () async {
    phone.setMockMethodCallHandler(
      channel,
      (_) => throw PlatformException(code: 'no'),
    );
    await links.copySecret(invitation);
    expect(plain, isEmpty);
  });
}
