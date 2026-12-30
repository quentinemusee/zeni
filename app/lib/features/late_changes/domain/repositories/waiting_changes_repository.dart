import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';

/// The changes kept on the phone until the server takes them, in the order
/// they were made, and the kinds the server said it takes late.
abstract interface class WaitingChangesRepository {
  /// Every change kept, each time one moves.
  Stream<List<WaitingChange>> watch();

  /// Every change kept.
  Future<List<WaitingChange>> all();

  /// Keeps [change] after the others.
  Future<void> add(WaitingChange change);

  /// Puts [change] in the place of the one with its id.
  Future<void> replace(WaitingChange change);

  /// Forgets the changes with [ids].
  Future<void> remove(Iterable<String> ids);

  /// Puts [change] in the place of the one with its id, as long as that one
  /// never left the phone; tells whether it did. Once it may have reached
  /// the server, what it holds no longer moves.
  Future<bool> replaceUnsent(WaitingChange change);

  /// Forgets the change with [id], as long as it never left the phone; tells
  /// whether it did.
  Future<bool> removeUnsent(String id);

  /// Notes what became of the change with [id] once sent, and nothing else:
  /// what it holds stays as it left.
  Future<void> mark(
    String id, {
    required ChangeState state,
    ChangeWord? word,
    int? attempts,
  });

  /// Marks the change with [id] as on its way, before anything is sent: it
  /// may reach the server from now on. Returns it as it is kept, `null` when
  /// it no longer waits.
  Future<WaitingChange?> leave(String id);

  /// The kinds the server takes late, each time they are learnt.
  Stream<Set<ChangeKind>> watchKinds();

  /// The kinds the server takes late, as it last said.
  Future<Set<ChangeKind>> kinds();

  /// Remembers the [kinds] the server takes late.
  Future<void> saveKinds(Set<ChangeKind> kinds);
}

/// Sends a change to the server.
abstract interface class ChangeSender {
  /// Sends [change] under its id, and tells what the server made of it.
  Future<Result<ChangeWord, Failure>> send(WaitingChange change);
}
