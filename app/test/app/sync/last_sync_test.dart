import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/database/app_database.dart';

void main() {
  test('remembers the last sync only', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final store = LastSyncStore(database);
    final dates = [DateTime(2026, 12, 16, 10), DateTime(2026, 12, 17, 8, 30)];
    final seen = expectLater(store.watch(), emitsInOrder([null, ...dates]));
    for (final date in dates) {
      await pumpEventQueue();
      await store.write(date);
    }
    await seen;
  });
}
