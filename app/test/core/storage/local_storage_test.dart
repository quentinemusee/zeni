import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/features/spaces/data/selected_space_store.dart';

class MockStorage extends Mock implements FlutterSecureStorage;

/// What the phone remembers between two launches.
void main() {
  late MockStorage storage;
  late Map<String, String> kept;

  setUp(() {
    storage = MockStorage();
    kept = {};
    when(() => storage.read(key: any(named: 'key')))
        .thenAnswer((call) async => kept[call.namedArguments[#key]]);
    when(
      () => storage.write(
        key: any(named: 'key'),
        value: any(named: 'value'),
      ),
    ).thenAnswer((call) async {
      kept[call.namedArguments[#key]! as String] =
          call.namedArguments[#value]! as String;
    });
  });

  group('LocalFlags', () {
    test('remembers each answer', () async {
      final flags = LocalFlags(storage);
      expect(await flags.read('hidden'), isFalse);
      await flags.write('hidden', value: true);
      expect(await flags.read('hidden'), isTrue);
      expect(await flags.read('other'), isFalse);
      await flags.write('hidden', value: false);
      expect(await flags.read('hidden'), isFalse);
    });

    test('does without the storage when it fails', () async {
      // The keys of the phone can be lost, after a backup is restored.
      final broken = PlatformException(code: 'BadPaddingException');
      when(() => storage.read(key: any(named: 'key'))).thenThrow(broken);
      when(
        () => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenThrow(broken);
      final flags = LocalFlags(storage);
      await flags.write('hidden', value: true);
      expect(await flags.read('hidden'), isFalse);
    });
  });

  test('SelectedSpaceStore remembers the space shown', () async {
    final store = SelectedSpaceStore(storage);
    expect(await store.read(), isNull);
    await store.write('space-home');
    expect(await store.read(), 'space-home');
  });
}
