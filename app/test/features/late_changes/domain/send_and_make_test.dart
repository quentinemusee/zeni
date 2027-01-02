import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/send_waiting_changes.dart';

import 'changes.dart';

void main() {
  const down = Err<ChangeWord, Failure>(NotFoundFailure());
  const cut = Err<ChangeWord, Failure>(NetworkFailure());

  group('sending', () {
    test('goes in order, and each change tells what became of it', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food')),
        waiting('c2', sort('t2', 'food')),
        waiting('c3', balance('a1', 1)),
        waiting('c4', sort('t4', 'food')),
        waiting('r1', sort('t5', 'food'), state: .returned, word: .kept),
      ]);
      final sender = ScriptedSender({
        'c2': [const Ok(.kept)],
        'c3': [const Ok(.goneAccount)],
        'c4': [const Ok(.notYours)],
      });
      expect(await SendWaitingChanges(changes, sender)('me'), isTrue);
      expect(
        [for (final change in sender.sent) change.id],
        ['c1', 'c2', 'c3', 'c4'],
      );
      // It left: nothing takes it back any more.
      expect(sender.sent.first.left, isTrue);
      expect(sender.sent.first.state, ChangeState.sending);
      expect(changes.states, [
        'c1 sent',
        'c2 returned',
        'c3 returned',
        'r1 returned',
      ]);
      expect(changes['c1'].word, ChangeWord.applied);
      expect(changes['c2'].word, ChangeWord.kept);
      expect(changes['c3'].word, ChangeWord.goneAccount);
    });

    test('stops without a network, and nothing is lost', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food')),
        waiting('c2', sort('t2', 'food')),
      ]);
      final sender = ScriptedSender({
        'c1': [cut],
      });
      expect(await SendWaitingChanges(changes, sender)('me'), isFalse);
      expect(sender.sent, hasLength(1));
      expect(changes.states, ['c1 waiting', 'c2 waiting']);
      expect(changes['c1'].left, isTrue);
      expect(changes['c1'].attempts, 0);
    });

    test('never sends the changes of someone else', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food'), userId: 'someone'),
      ]);
      final sender = ScriptedSender({});
      expect(await SendWaitingChanges(changes, sender)('me'), isTrue);
      expect(await SendWaitingChanges(changes, sender)(null), isTrue);
      expect(sender.sent, isEmpty);
      expect(changes.states, ['c1 waiting']);
    });

    test('a failure holds the changes of its target, not the others', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food', seen: ['misc']), left: true),
        waiting('c2', sort('t1', 'gifts', seen: ['food'])),
        waiting('c3', sort('t2', 'food')),
      ]);
      final sender = ScriptedSender({
        'c1': [down],
      });
      final send = SendWaitingChanges(changes, sender);
      await send('me');
      expect([for (final change in sender.sent) change.id], ['c1', 'c3']);
      expect(changes.states, ['c1 waiting', 'c2 waiting', 'c3 sent']);
      expect(changes['c1'].attempts, 1);

      // The third time, the user is told, and the next one takes its place.
      await send('me');
      expect(changes.states, ['c1 waiting', 'c2 waiting', 'c3 sent']);
      await send('me');
      expect(changes['c1'].state, ChangeState.returned);
      expect(changes['c1'].word, ChangeWord.failed);
      expect(changes['c1'].attempts, SendWaitingChanges.maxAttempts);
      expect((changes['c2'].change as SortChange).seen, seenIn(['misc']));
      expect(changes['c2'].state, ChangeState.sent);
    });

    test('a balance that fails hands over what it was made on', () async {
      final changes = MemoryChanges([
        waiting('c1', balance('a1', 200), attempts: 2),
        waiting('c2', balance('a1', 300, seen: 200)),
      ]);
      await SendWaitingChanges(
        changes,
        ScriptedSender({
          'c1': [down],
        }),
      )('me');
      expect((changes['c2'].change as BalanceChange).seenCents, 100);
    });

    test('a sharing that fails holds what follows, and hands over', () async {
      final shared = sharedWith('g1', -1000);
      final changes = MemoryChanges([
        waiting('c1', share('t1', const Sharing.none(), seen: shared)),
        waiting('c2', sort('t1', 'food')),
        waiting('c3', share('t1', shared)),
      ]);
      final sender = ScriptedSender({
        'c1': [down],
      });
      final send = SendWaitingChanges(changes, sender);
      await send('me');
      // The transaction is not back in the space of the user yet.
      expect([for (final change in sender.sent) change.id], ['c1']);
      await send('me');
      await send('me');
      expect(changes['c1'].word, ChangeWord.failed);
      expect((changes['c3'].change as ShareChange).seen, same(shared));
      expect(changes['c2'].state, ChangeState.sent);
    });

    test('a change that left is handed over too', () async {
      final changes = MemoryChanges([
        waiting('c1', balance('a1', 200), attempts: 2),
        waiting('c2', balance('a1', 300, seen: 200), left: true),
        waiting('c3', balance('a2', 300), attempts: 2),
      ]);
      await SendWaitingChanges(
        changes,
        ScriptedSender({
          'c1': [down],
          'c2': [cut],
          'c3': [down],
        }),
      )('me');
      expect((changes['c2'].change as BalanceChange).seenCents, 100);
      expect(changes['c2'].left, isTrue);
    });

    test('what a change holds no longer moves once it left', () async {
      final changes = MemoryChanges([waiting('c1', sort('t1', 'food'))]);
      final make = MakeChange(changes);
      // While the server answers, the user chooses again, then takes back.
      final sender = _Meanwhile(() async {
        expect(await make.undo('c1'), isFalse);
        await make.keep(waiting('c2', sort('t1', 'gifts', seen: ['food'])));
      });
      await SendWaitingChanges(changes, sender)('me');
      expect(changes.states, ['c1 sent', 'c2 waiting']);
      expect((changes['c1'].change as SortChange).categoryId, 'food');
      expect(changes['c1'].word, ChangeWord.applied);
      expect((changes['c2'].change as SortChange).categoryId, 'gifts');
    });

    test('what was put above everything stays so after a failure', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food'), attempts: 2),
        waiting('c2', sort('t1', 'gifts', seen: null)),
        waiting('c3', balance('a1', 200), attempts: 2),
      ]);
      await SendWaitingChanges(
        changes,
        ScriptedSender({
          'c1': [down],
          'c3': [down],
        }),
      )('me');
      expect((changes['c2'].change as SortChange).seen, isNull);
      expect(changes['c3'].state, ChangeState.returned);
    });

    test('alerts that cannot be read are given up in silence', () async {
      final changes = MemoryChanges([
        waiting('c1', ReadChange(madeAt), attempts: 2),
      ]);
      await SendWaitingChanges(
        changes,
        ScriptedSender({
          'c1': [down],
        }),
      )('me');
      expect(changes.queue, isEmpty);
    });

    test('a change taken back meanwhile is not sent', () async {
      final changes = _Vanishing([waiting('c1', sort('t1', 'food'))]);
      final sender = ScriptedSender({});
      expect(await SendWaitingChanges(changes, sender)('me'), isTrue);
      expect(sender.sent, isEmpty);
    });
  });

  group('making a change', () {
    Future<Result<void, Failure>> never() => fail('The server was asked.');

    test('offline keeps it without asking', () async {
      final changes = MemoryChanges();
      final made = await MakeChange(changes)(
        waiting('c1', sort('t1', 'food')),
        offline: true,
        attempt: never,
      );
      expect(made.valueOrNull?.keptId, 'c1');
      expect(made.valueOrNull?.isKept, isTrue);
      expect(made.valueOrNull?.canUndo, isTrue);
      expect(changes.states, ['c1 waiting']);
    });

    test('one that leaves at once is kept, and nothing is told', () {
      const made = Made.leaving('c1');
      expect(made.keptId, 'c1');
      expect(made.isKept, isTrue);
      expect(made.isLeaving, isTrue);
      expect(made.canUndo, isFalse);
      expect(const Made.saved().isLeaving, isFalse);
      expect(const Made.kept('c1', canUndo: true).isLeaving, isFalse);
    });

    test('online asks as ever', () async {
      final changes = MemoryChanges();
      final make = MakeChange(changes);
      final change = waiting('c1', sort('t1', 'food'));
      final made = await make(
        change,
        offline: false,
        attempt: () async => const Ok(null),
      );
      expect(made.valueOrNull?.isKept, isFalse);
      expect(made.valueOrNull?.canUndo, isFalse);
      final refused = await make(
        change,
        offline: false,
        attempt: () async => const Err(NotFoundFailure()),
      );
      expect(refused.failureOrNull, isA<NotFoundFailure>());
      expect(changes.queue, isEmpty);
    });

    test('an answer that never came keeps it, for good', () async {
      final changes = MemoryChanges();
      final made = await MakeChange(changes)(
        waiting('c1', sort('t1', 'food')),
        offline: false,
        attempt: () async => const Err(NetworkFailure()),
      );
      expect(made.valueOrNull?.isKept, isTrue);
      expect(made.valueOrNull?.canUndo, isFalse);
      expect(changes['c1'].left, isTrue);
    });

    test('a kind the server does not take late is never kept', () async {
      final changes = MemoryChanges()..known = {ChangeKind.read};
      final make = MakeChange(changes);
      final change = waiting('c1', sort('t1', 'food'));
      var asked = 0;
      Future<Result<void, Failure>> attempt() async {
        asked++;
        return const Err(NetworkFailure());
      }

      final offline = await make(change, offline: true, attempt: attempt);
      final online = await make(change, offline: false, attempt: attempt);
      expect(offline.failureOrNull, isA<NetworkFailure>());
      expect(online.failureOrNull, isA<NetworkFailure>());
      expect(asked, 2);
      expect(changes.queue, isEmpty);
    });

    test('keeping merges with what waits, and clears what came back', () async {
      final changes = MemoryChanges([
        waiting('r1', sort('t1', 'gifts'), state: .returned, word: .kept),
        waiting('c1', sort('t2', 'food', seen: ['misc'])),
      ]);
      final make = MakeChange(changes);
      final replaced = await make.keep(
        waiting('c2', sort('t2', 'gifts', seen: ['food'])),
      );
      expect(replaced.keptId, 'c1');
      expect(replaced.canUndo, isTrue);
      final added = await make.keep(waiting('c3', sort('t1', 'food')));
      expect(added.keptId, 'c3');
      expect(changes.states, ['c1 waiting', 'c3 waiting']);
      final removed = await make.keep(
        waiting('c4', sort('t2', 'misc', seen: ['gifts'])),
      );
      expect(removed.canUndo, isFalse);
      expect(changes.states, ['c3 waiting']);
    });

    test('a choice that leaves meanwhile is followed, not rewritten', () async {
      final changes = _Leaving([
        waiting('c1', sort('t1', 'food', seen: ['misc'])),
      ]);
      final made = await MakeChange(changes)
          .keep(waiting('c2', sort('t1', 'gifts', seen: ['food'])));
      expect(made.keptId, 'c2');
      expect(changes.states, ['c1 sending', 'c2 waiting']);
      expect((changes['c1'].change as SortChange).categoryId, 'food');
      expect((changes['c2'].change as SortChange).seen, seenIn(['food']));
    });

    test('a choice that leaves meanwhile is not taken back', () async {
      final changes = _Leaving([
        waiting('c1', sort('t1', 'food', seen: ['misc'])),
      ]);
      // Back to what the screen showed first: the server has to be told.
      final made = await MakeChange(changes)
          .keep(waiting('c2', sort('t1', 'misc', seen: ['food'])));
      expect(made.keptId, 'c2');
      expect(changes.states, ['c1 sending', 'c2 waiting']);
    });

    test('what the server takes settles what waited for it', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food')),
        waiting('c2', sort('t2', 'food')),
        waiting('c3', sort('t1', 'gifts'), state: .sent, left: true),
        waiting('c4', sort('t1', 'misc'), state: .returned, word: .kept),
        waiting('c5', sort('t1', 'misc'), userId: 'someone'),
      ]);
      final made = await MakeChange(changes)(
        waiting('c6', sort('t1', 'sport')),
        offline: false,
        attempt: () async => const Ok(null),
      );
      expect(made.valueOrNull?.isKept, isFalse);
      // Nothing of that transaction is sent later, nor hides the new value.
      expect(changes.states, ['c2 waiting', 'c5 waiting']);
    });

    test('a repayment the server takes settles no other', () async {
      final changes = MemoryChanges([
        waiting('c1', settle(5000), state: .returned, word: .kept),
      ]);
      await MakeChange(changes)(
        waiting('c2', settle(3000)),
        offline: false,
        attempt: () async => const Ok(null),
      );
      expect(changes.states, ['c1 returned']);
    });

    test('what never left can be taken back', () async {
      final changes = MemoryChanges([
        waiting('c1', sort('t1', 'food')),
        waiting('c2', sort('t2', 'food'), left: true),
      ]);
      final make = MakeChange(changes);
      expect(await make.undo('c1'), isTrue);
      expect(await make.undo('c2'), isFalse);
      expect(await make.undo('gone'), isFalse);
      expect(changes.states, ['c2 waiting']);
    });
  });
}

/// Changes whose first one leaves for the server right after they are read.
class _Leaving extends MemoryChanges {
  new(super.changes);

  bool _left = false;

  @override
  Future<List<WaitingChange>> all() async {
    final read = await super.all();
    if (!_left) {
      _left = true;
      await leave(read.first.id);
    }
    return read;
  }
}

/// A server during whose answer something happens.
class _Meanwhile implements ChangeSender {
  new(this._happens);

  final Future<void> Function() _happens;
  bool _happened = false;

  @override
  Future<Result<ChangeWord, Failure>> send(WaitingChange change) async {
    if (!_happened) {
      _happened = true;
      await _happens();
    }
    return const Ok(.applied);
  }
}

/// Changes that are gone when they are about to leave.
class _Vanishing extends MemoryChanges {
  new(super.changes);

  @override
  Future<WaitingChange?> leave(String id) async => null;
}
