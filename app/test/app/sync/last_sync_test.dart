import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/database/app_database.dart';

void main() {
  late AppDatabase database;

  LastSyncStore newStore() {
    database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    return LastSyncStore(database);
  }

  test('remembers the last sync only', () async {
    final store = newStore();
    final dates = [DateTime(2026, 12, 16, 10), DateTime(2026, 12, 17, 8, 30)];
    final seen = expectLater(store.watch(), emitsInOrder([null, ...dates]));
    for (final date in dates) {
      await pumpEventQueue();
      await store.write(date);
    }
    await seen;
  });

  test('tells the accounts from everything', () async {
    final store = newStore();
    final date = DateTime(2026, 12, 16, 10);
    await store.write(date, .accounts);
    expect(await store.watch(.accounts).first, date);
    expect(await store.watch().first, isNull);

    final later = date.add(const Duration(hours: 1));
    await store.write(later);
    expect(await store.watch().first, later);
    expect(await store.watch(.accounts).first, date);
  });

  test('dates nothing once the session is over', () async {
    final store = newStore();
    await database.close();
    await expectLater(store.write(DateTime(2026)), completes);
  });
}
