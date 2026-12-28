import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/platform/documents.dart';

/// What the phone is asked about the files of the user, for `Documents.kt`.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final phone =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('zeni/documents');
  const files = EventChannel('zeni/documents/opened');
  const documents = Documents();
  final bytes = Uint8List.fromList([1, 2, 3]);
  MethodCall? asked;

  void answer(Object? Function() run) =>
      phone.setMockMethodCallHandler(channel, (call) async {
        asked = call;
        return run();
      });

  tearDown(() {
    phone
      ..setMockMethodCallHandler(channel, null)
      ..setMockStreamHandler(files, null);
  });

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
    for (final (error, isTooBig) in [('too_big', true), ('failed', false)]) {
      answer(() => {'error': error});
      final picked = await documents.pick();
      expect((picked! as UnreadDocument).isTooBig, isTooBig);
    }
    // No app shows the files of the phone.
    answer(() => throw PlatformException(code: 'failed'));
    expect(await documents.pick(), isA<UnreadDocument>());
    phone.setMockMethodCallHandler(channel, null);
    expect(await documents.pick(), isA<UnreadDocument>());
  });

  test('brings the files that other apps open with Zeni', () async {
    late MockStreamHandlerEventSink android;
    phone.setMockStreamHandler(
      files,
      MockStreamHandler.inline(onListen: (_, sink) => android = sink),
    );
    final opened = <PickedDocument>[];
    final listening = documents.opened().listen(opened.add);
    await pumpEventQueue();
    android
      ..success({'name': 'december.csv', 'bytes': bytes})
      ..success({'error': 'too_big'});
    await pumpEventQueue();
    expect((opened.first as ReadDocument).name, 'december.csv');
    expect((opened.first as ReadDocument).bytes, bytes);
    expect((opened.last as UnreadDocument).isTooBig, isTrue);
    await listening.cancel();
  });

  test('saves files where the user wants them', () async {
    answer(() => true);
    final files = {'operations.csv': bytes};
    expect(await documents.save('zeni.csv', files), SaveOutcome.saved);
    expect(asked?.method, 'save');
    expect(asked?.arguments, {
      'name': 'zeni.csv',
      'files': [
        ['operations.csv', bytes],
      ],
    });

    answer(() => null);
    expect(await documents.save('zeni.csv', files), SaveOutcome.cancelled);
    answer(() => throw PlatformException(code: 'failed'));
    expect(await documents.save('zeni.csv', files), SaveOutcome.failed);
    phone.setMockMethodCallHandler(channel, null);
    expect(await documents.save('zeni.csv', files), SaveOutcome.failed);
  });

  test('sends the files of an archive in their order', () async {
    answer(() => true);
    // Android forgets the order of a map: these would come out as budgets,
    // accounts, transactions.
    const names = ['transactions.csv', 'accounts.csv', 'budgets.csv'];
    await documents.save('zeni.zip', {for (final name in names) name: bytes});
    final sent = (asked!.arguments as Map<Object?, Object?>)['files'];
    expect(sent, [
      for (final name in names) [name, bytes],
    ]);
  });
}
