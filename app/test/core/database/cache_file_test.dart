import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// The local cache on a real disk.
void main() {
  late Directory folder;
  late File file;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('zeni_cache');
    file = File(p.join(folder.path, 'support', 'cache'));
    file.parent.createSync();
    Directory(p.join(folder.path, 'documents')).createSync();
  });

  tearDown(() => folder.deleteSync(recursive: true));

  CacheFile cache() => CacheFile(
    directory: () async => file.parent,
    oldDirectory: () async => Directory(p.join(folder.path, 'documents')),
  );

  AppDatabase open(
    CacheFile cache, {
    String user = 'camille',
    int version = AppDatabase.version,
  }) => AppDatabase(cache.open(user, version: version));

  Future<void> addSpace(AppDatabase database, String name) => database
      .into(database.spacesTable)
      .insert(
        SpacesTableCompanion.insert(
          id: name,
          kind: SpaceKind.personal,
          name: Value(name),
          budgetMonthStartDay: 1,
        ),
      );

  Future<List<String?>> names(AppDatabase database) =>
      database.select(database.spacesTable).map((space) => space.name).get();

  /// Fills the cache of Camille, then stops the app.
  Future<void> fill() async {
    final first = cache();
    final database = open(first);
    await addSpace(database, 'Livret de famille');
    await first.close(database);
  }

  test('keeps what the user saw from one launch to the next', () async {
    await fill();
    final next = cache();
    final database = open(next);
    expect(await names(database), ['Livret de famille']);
    await next.close(database);
  });

  test('cannot be read without the key', () async {
    await fill();
    final content = latin1.decode(file.readAsBytesSync());
    expect(content, isNot(contains('Livret de famille')));
    expect(content, isNot(contains('SQLite format')));
    expect(content, isNot(contains('CREATE TABLE')));
  });

  test('shows nothing to another user', () async {
    await fill();
    final next = cache();
    final database = open(next, user: 'alex');
    expect(await names(database), isEmpty);
    await next.close(database);

    // Nor does it come back for the first one.
    final last = cache();
    final again = open(last);
    expect(await names(again), isEmpty);
    await last.close(again);
  });

  test('starts again when the tables changed', () async {
    await fill();
    final next = cache();
    final database = open(next, version: AppDatabase.version + 1);
    expect(await names(database), isEmpty);
    await next.close(database);
  });

  test('starts again without its key', () async {
    await fill();
    FlutterSecureStorage.setMockInitialValues({});
    final next = cache();
    final database = open(next);
    expect(await names(database), isEmpty);
    await addSpace(database, 'Again');
    await next.close(database);

    final last = cache();
    final again = open(last);
    expect(await names(again), ['Again']);
    await last.close(again);
  });

  test('starts again from a damaged file', () async {
    await fill();
    final bytes = file.readAsBytesSync();
    file.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
    final next = cache();
    final database = open(next);
    expect(await names(database), isEmpty);
    await next.close(database);
  });

  test('leaves nothing behind once deleted', () async {
    final only = cache();
    final database = open(only);
    await addSpace(database, 'Livret de famille');
    expect(file.existsSync(), isTrue);

    // Even what still reads or writes is over first.
    final late = names(database).onError((_, _) => const []);
    final closed = only.close(database);
    await only.delete();
    await closed;
    await late;
    expect(file.parent.listSync(), isEmpty);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
    await expectLater(names(database), throwsA(anything));
  });

  test('is left alone by what runs while the app is closed', () async {
    await fill();
    final inMemory = CacheInMemory();
    final database = AppDatabase(
      inMemory.open('camille', version: AppDatabase.version),
    );
    expect(await names(database), isEmpty);
    await addSpace(database, 'Again');
    expect(await names(database), ['Again']);
    await inMemory.close(database);
    await inMemory.delete();

    final next = cache();
    final again = open(next);
    expect(await names(again), ['Livret de famille']);
    await next.close(again);
  });

  test('deletes the readable cache of the first versions', () async {
    final old = File(p.join(folder.path, 'documents', 'zeni.sqlite'))
      ..writeAsStringSync('SQLite format 3');
    final next = cache();
    final database = open(next);
    expect(await names(database), isEmpty);
    expect(old.existsSync(), isFalse);
    await next.close(database);
  });
}
