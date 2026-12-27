import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/documents.dart';

/// What the phone is asked about the files of the user, for `Documents.kt`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/documents');
  const documents = Documents();
  final bytes = Uint8List.fromList([1, 2, 3]);
  MethodCall? asked;

  void answer(Object? Function() run) =>
      phone.setMockMethodCallHandler(channel, (call) async {
        asked = call;
        return run();
      });

  tearDown(() => phone.setMockMethodCallHandler(channel, null));

  test('reads the file the user picks', () async {
    answer(() => {'name': 'december.csv', 'bytes': bytes});
    final picked = await documents.pick();
    expect(asked?.method, 'pick');
    expect((picked! as ReadDocument).name, 'december.csv');
    expect((picked as ReadDocument).bytes, bytes);

    answer(() => null);
    expect(await documents.pick(), isNull);
  });

  test('says why a file cannot be read', () async {
    for (final (code, isTooBig) in [('too_big', true), ('failed', false)]) {
      answer(() => throw PlatformException(code: code));
      final picked = await documents.pick();
      expect((picked! as UnreadDocument).isTooBig, isTooBig);
    }
    phone.setMockMethodCallHandler(channel, null);
    expect(await documents.pick(), isA<UnreadDocument>());
  });

  test('saves files where the user wants them', () async {
    answer(() => true);
    final files = {'operations.csv': bytes};
    expect(await documents.save('zeni.csv', files), SaveOutcome.saved);
    expect(asked?.method, 'save');
    expect(asked?.arguments, {'name': 'zeni.csv', 'files': files});

    answer(() => null);
    expect(await documents.save('zeni.csv', files), SaveOutcome.cancelled);
    answer(() => throw PlatformException(code: 'failed'));
    expect(await documents.save('zeni.csv', files), SaveOutcome.failed);
    phone.setMockMethodCallHandler(channel, null);
    expect(await documents.save('zeni.csv', files), SaveOutcome.failed);
  });
}
