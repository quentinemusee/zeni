import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';

import '../../support/fake_supabase.dart';

/// What the tables of each version look like. When this test fails, the tables
/// changed: increase [AppDatabase.version] and write its line here, else the
/// phones would open their old file with the new tables.
const _tables = {
  14: '272fd5152b137ca15a75651d32160c4dbd48028c',
  15: 'ae69b22de0c2a78f56c0fe12a738c9a9c1a8986d',
  16: 'b6410e7abe17b83f9afa73c607a71743d0807dd5',
  17: '4be93f4f0d2984d447d75d3c7fe549cb236730e0',
  18: '02e49f6f677a47cdc0fe9f14f530f1906634a23e',
  19: 'fabbbb63cc2f1ddff194f679ec11af4445464843',
  20: 'f62507ea77ee35a4f4f58f333897abd362b98418',
  21: 'ef51c4d3f9b758fb784d5413a8c83ec2705f7456',
  22: '5b31a73539d4a6a4a3cb3b369fa7dc24f3a928b1',
};

void main() {
  test('new tables have a new version', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final tables = await database
        .customSelect('select sql from sqlite_master order by name')
        .map((row) => row.readNullable<String>('sql'))
        .get();
    final now = '${sha1.convert(utf8.encode(tables.join('\n')))}';
    expect(
      {AppDatabase.version: now},
      {AppDatabase.version: _tables[AppDatabase.version]},
    );
  });

  group('the cache', () {
    late Directory folder;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      folder = Directory.systemTemp.createTempSync('zeni_session');
    });

    tearDown(() => folder.deleteSync(recursive: true));

    test('goes with the session', () async {
      final server = FakeSupabase();
      await server.client.auth.setInitialSession(FakeSupabase.session());
      final file = CacheFile(
        directory: () async => folder,
        oldDirectory: () async => folder,
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(server.client),
          cacheFileProvider.overrideWithValue(file),
        ],
      )..listen(appDatabaseProvider, (_, _) {});
      final database = container.read(appDatabaseProvider);
      final version = await database
          .customSelect('pragma user_version')
          .map((row) => row.read<int>('user_version'))
          .getSingle();
      expect(version, AppDatabase.version);
      expect(folder.listSync(), isNotEmpty);

      await server.client.auth.signOut();
      await pumpEventQueue();
      final next = container.read(appDatabaseProvider);
      expect(next, isNot(same(database)));
      // An answer that comes late has nowhere to go.
      await expectLater(
        database.customStatement('create table late (id text)'),
        throwsA(isA<SessionIsOver>()),
      );
      container.dispose();
      // After all the others.
      await file.delete();
      expect(folder.listSync(), isEmpty);
    });

    test('stops what was being written', () async {
      final database = AppDatabase(NativeDatabase.memory());
      final closed = Completer<void>();
      final stopped = expectLater(
        database.transaction(() async {
          await closed.future;
          await database.customStatement('create table late (id text)');
        }),
        throwsA(isA<SessionIsOver>()),
      );
      await pumpEventQueue();
      await database.close();
      closed.complete();
      await stopped;
    });
  });
}
