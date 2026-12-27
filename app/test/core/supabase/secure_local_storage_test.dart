import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/supabase/secure_local_storage.dart';

class MockStorage extends Mock implements FlutterSecureStorage;

/// The session of the user, between two launches.
void main() {
  test('is kept until the user signs out', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final storage = SecureLocalStorage();
    await storage.initialize();
    expect(await storage.hasAccessToken(), isFalse);
    await storage.persistSession('first');
    await storage.persistSession('second');
    expect(await storage.hasAccessToken(), isTrue);
    expect(await SecureLocalStorage().accessToken(), 'second');
    await storage.removePersistedSession();
    expect(await storage.hasAccessToken(), isFalse);
    expect(await storage.accessToken(), isNull);
  });

  group('tells when the last one is on the phone', () {
    late MockStorage phone;
    late Completer<void> writing;

    setUp(() {
      phone = MockStorage();
      writing = Completer();
      when(
        () => phone.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        ),
      ).thenAnswer((_) => writing.future);
    });

    test('at once when there is none', () async {
      await expectLater(SecureLocalStorage(phone).saved, completes);
    });

    test('once it is written', () async {
      final storage = SecureLocalStorage(phone);
      final given = storage.persistSession('session');
      var isSaved = false;
      final saved = storage.saved.then((_) => isSaved = true);
      await pumpEventQueue();
      expect(isSaved, isFalse);
      writing.complete();
      await given;
      await saved;
    });

    test('even when the phone refuses it', () async {
      final storage = SecureLocalStorage(phone);
      final given = storage.persistSession('session');
      final refused = expectLater(given, throwsA(isA<PlatformException>()));
      writing.completeError(PlatformException(code: 'KeyStoreException'));
      await refused;
      await expectLater(storage.saved, completes);
    });
  });
}
