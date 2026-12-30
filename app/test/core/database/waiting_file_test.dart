import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:zeni/core/database/waiting_database.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/features/late_changes/data/drift_waiting_changes_repository.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';

/// The changes kept on the phone, on a real disk.
void main() {
  late Directory folder;
  late File file;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    folder = Directory.systemTemp.createTempSync('zeni_waiting');
    file = File(p.join(folder.path, 'waiting'));
  });

  tearDown(() => folder.deleteSync(recursive: true));

  WaitingFile waitingFile() => WaitingFile(directory: () async => folder);

  DriftWaitingChangesRepository changes(WaitingDatabase database) =>
      DriftWaitingChangesRepository(database, const LocalFlags());

  WaitingChange sort(String id, {String user = 'camille'}) => WaitingChange(
    id: id,
    userId: user,
    madeAt: DateTime.utc(2026, 12, 16, 10),
    change: const SortChange(
      transactionId: 't1',
      categoryId: 'food',
      applyToPast: false,
      seen: [],
      spaceId: 's1',
      label: 'Boulangerie des Pentes',
      amount: Money.eur(-991),
      categoryName: 'Groceries',
    ),
  );

  /// Camille keeps a change, then the app stops.
  Future<void> keep() async {
    final first = waitingFile();
    final database = WaitingDatabase(first.open('camille'));
    await changes(database).add(sort('c1'));
    await first.close(database);
  }

  test('keeps a change from one launch to the next, as it was', () async {
    await keep();
    final next = waitingFile();
    final database = WaitingDatabase(next.open('camille'));
    final kept = (await changes(database).all()).single;
    expect(kept.id, 'c1');
    expect(kept.userId, 'camille');
    expect(kept.madeAt.toUtc(), DateTime.utc(2026, 12, 16, 10));
    expect(kept.state, ChangeState.waiting);
    expect(kept.left, isFalse);
    expect((kept.change as SortChange).label, 'Boulangerie des Pentes');
    expect(await next.takeLost(), isFalse);
    await next.close(database);
  });

  test('cannot be read without the key', () async {
    await keep();
    final content = latin1.decode(file.readAsBytesSync());
    expect(content, isNot(contains('Boulangerie')));
    expect(content, isNot(contains('SQLite format')));
    expect(content, isNot(contains('CREATE TABLE')));
  });

  test('only exists while something waits', () async {
    await keep();
    expect(file.existsSync(), isTrue);
    final next = waitingFile();
    final database = WaitingDatabase(next.open('camille'));
    await changes(database).remove(['c1']);
    await next.close(database);
    expect(folder.listSync(), isEmpty);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test('shows nothing to another user, and tells them nothing', () async {
    await keep();
    final next = waitingFile();
    final database = WaitingDatabase(next.open('alex'));
    expect(await changes(database).all(), isEmpty);
    expect(await next.takeLost(), isFalse);
    await next.close(database);

    // Nor does it come back for the first one.
    final last = waitingFile();
    final again = WaitingDatabase(last.open('camille'));
    expect(await changes(again).all(), isEmpty);
    expect(await last.takeLost(), isFalse);
    await last.close(again);
  });

  test('tells its owner when the key is gone', () async {
    await keep();
    FlutterSecureStorage.setMockInitialValues({});
    final next = waitingFile();
    final database = WaitingDatabase(next.open('camille'));
    expect(await changes(database).all(), isEmpty);
    expect(await next.takeLost(), isTrue);
    // Once.
    expect(await next.takeLost(), isFalse);
    await next.close(database);
  });

  test('tells nobody else when the key is gone', () async {
    await keep();
    FlutterSecureStorage.setMockInitialValues({});
    final next = waitingFile();
    final database = WaitingDatabase(next.open('alex'));
    expect(await changes(database).all(), isEmpty);
    expect(await next.takeLost(), isFalse);
    await next.close(database);
  });

  test('a phone that fails to give the key once loses nothing', () async {
    await keep();
    final phone = _FlakyKeys()..isDown = true;

    final next = WaitingFile(storage: phone, directory: () async => folder);
    final database = WaitingDatabase(next.open('camille'));
    final repository = DriftWaitingChangesRepository(
      database,
      const LocalFlags(),
      lasts: next.lasts,
    );
    await repository.saveKinds({ChangeKind.sort});
    // Nothing is shown, nothing is told as lost, and nothing more is kept:
    // it would not outlive the app.
    expect(await repository.all(), isEmpty);
    expect(await next.takeLost(), isFalse);
    expect(await next.lasts(), isFalse);
    expect(await repository.kinds(), isEmpty);
    await repository.close();
    await next.close(database);
    expect(file.existsSync(), isTrue);

    // The phone answers again: everything is there.
    phone.isDown = false;
    final last = WaitingFile(storage: phone, directory: () async => folder);
    final again = WaitingDatabase(last.open('camille'));
    expect((await changes(again).all()).single.id, 'c1');
    expect(await last.lasts(), isTrue);
    expect(await changes(again).kinds(), {ChangeKind.sort});
    await last.close(again);
  });

  test('a change written while the file closes is not deleted', () async {
    // The write goes a little later each time: before the close looks at
    // what waits, right after, or once all is closed.
    for (var turns = 0; turns < 40; turns++) {
      final first = waitingFile();
      final database = WaitingDatabase(first.open('camille'));
      final repository = changes(database);
      expect(await repository.all(), isEmpty);
      final closing = first.close(database);
      for (var i = 0; i < turns; i++) {
        await (i < 20
            ? Future<void>.microtask(() {})
            : Future<void>.delayed(Duration.zero));
      }
      var isWritten = true;
      try {
        await repository.add(sort('c1'));
      } on Object {
        isWritten = false;
      }
      await closing;

      final next = waitingFile();
      final again = WaitingDatabase(next.open('camille'));
      expect(
        await changes(again).all(),
        hasLength(isWritten ? 1 : 0),
        reason: 'written after $turns turns',
      );
      expect(await next.takeLost(), isFalse);
      await changes(again).remove(['c1']);
      await next.close(again);
    }
  });

  test('tells its owner when the file is damaged', () async {
    await keep();
    final bytes = file.readAsBytesSync();
    file.writeAsBytesSync(bytes.sublist(0, bytes.length ~/ 2));
    final next = waitingFile();
    final database = WaitingDatabase(next.open('camille'));
    expect(await changes(database).all(), isEmpty);
    expect(await next.takeLost(), isTrue);
    await next.close(database);
  });

  test('leaves nothing behind once deleted', () async {
    await keep();
    await waitingFile().delete();
    expect(folder.listSync(), isEmpty);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test('sends again what was on its way when the app stopped', () async {
    final first = waitingFile();
    final database = WaitingDatabase(first.open('camille'));
    final repository = changes(database);
    await repository.add(sort('c1'));
    final leaving = await repository.leave('c1');
    expect(leaving?.state, ChangeState.sending);
    expect(leaving?.left, isTrue);
    // It leaves once.
    expect(await repository.leave('c1'), isNull);
    await first.close(database);

    final next = waitingFile();
    final again = WaitingDatabase(next.open('camille'));
    final kept = (await changes(again).all()).single;
    expect(kept.state, ChangeState.waiting);
    expect(kept.left, isTrue);
    await next.close(again);
  });

  test(
    'a row that cannot be read comes back as lost, and is not sent',
    () async {
      final only = waitingFile();
      final database = WaitingDatabase(only.open('camille'));
      final repository = changes(database);
      await repository.add(sort('c1'));
      await repository.add(sort('c2'));
      await database.customStatement(
        "update waiting_changes set payload = '{' where id = 'c1'",
      );
      await database.customStatement(
        "update waiting_changes set state = 'later' where id = 'c2'",
      );
      final all = await repository.all();
      expect(
        [for (final change in all) change.state],
        [ChangeState.returned, ChangeState.returned],
      );
      expect(
        [for (final change in all) change.word],
        [ChangeWord.lost, ChangeWord.lost],
      );
      expect(all.first.change, isA<LostChanges>());
      expect(await repository.leave('c1'), isNull);
      await only.close(database);
    },
  );

  test('keeps the order, and what each change became', () async {
    final only = waitingFile();
    final database = WaitingDatabase(only.open('camille'));
    final repository = changes(database);
    await repository.add(sort('c2'));
    await repository.add(sort('c1'));
    await repository.replace(
      sort('c2').copyWith(state: .returned, word: .kept, attempts: 2),
    );
    await repository.remove(const []);
    final all = await repository.watch().first;
    expect([for (final change in all) change.id], ['c2', 'c1']);
    expect(all.first.word, ChangeWord.kept);
    expect(all.first.attempts, 2);
    await only.close(database);
  });

  test(
    'what left for the server is neither rewritten nor taken back',
    () async {
      final only = waitingFile();
      final database = WaitingDatabase(only.open('camille'));
      final repository = changes(database);
      await repository.add(sort('c1'));
      await repository.add(sort('c2'));
      final other = sort('c1').copyWith(
        change: const BalanceChange(
          accountId: 'a1',
          balance: Money.eur(500),
          seenCents: 100,
          spaceId: 's1',
          name: 'PEA',
        ),
      );
      expect(await repository.replaceUnsent(other), isTrue);
      expect((await repository.all()).first.change, isA<BalanceChange>());
      expect(await repository.removeUnsent('c2'), isTrue);
      expect(await repository.removeUnsent('c2'), isFalse);

      await repository.leave('c1');
      expect(await repository.replaceUnsent(sort('c1')), isFalse);
      expect(await repository.removeUnsent('c1'), isFalse);
      // The answer only says what became of it.
      await repository.mark('c1', state: .waiting, attempts: 1);
      expect(await repository.replaceUnsent(sort('c1')), isFalse);
      await repository.mark('c1', state: .returned, word: .kept);
      final kept = (await repository.all()).single;
      expect(kept.change, isA<BalanceChange>());
      expect(kept.state, ChangeState.returned);
      expect(kept.word, ChangeWord.kept);
      expect(kept.attempts, 1);
      expect(kept.left, isTrue);
      await only.close(database);
    },
  );

  test('the kinds the server takes are remembered beside it', () async {
    final only = waitingFile();
    final database = WaitingDatabase(only.open('camille'));
    final repository = changes(database);
    expect(await repository.kinds(), isEmpty);
    final told = repository.watchKinds().take(2).toList();
    await repository.saveKinds({ChangeKind.sort, ChangeKind.read});
    expect(await told, [
      <ChangeKind>{},
      {ChangeKind.sort, ChangeKind.read},
    ]);
    await repository.saveKinds({ChangeKind.sort});
    expect(await repository.kinds(), {ChangeKind.sort});
    await repository.close();
    await only.close(database);
    // The file is gone, they are not.
    expect(file.existsSync(), isFalse);
    expect(await changes(database).kinds(), {ChangeKind.sort});
  });

  test('what runs while the app is closed keeps nothing', () async {
    await keep();
    final other = WaitingInMemory();
    final database = WaitingDatabase(other.open('camille'));
    expect(await changes(database).all(), isEmpty);
    expect(await other.takeLost(), isFalse);
    await other.delete();
    await other.close(database);
    expect(file.existsSync(), isTrue);
  });
}

/// A phone whose Keystore sometimes does not answer.
class _FlakyKeys extends FlutterSecureStorage {
  bool isDown = false;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) => isDown
      ? Future.error(StateError('The Keystore does not answer.'))
      : super.read(key: key);
}
