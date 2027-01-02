import 'package:meta/meta.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';
import 'package:zeni/features/late_changes/domain/usecases/merge_change.dart';

/// How a change of the user ended.
@immutable
final class Made {
  /// The server has it.
  const new saved() : keptId = null, canUndo = false, isLeaving = false;

  /// The phone keeps it under [keptId] until the server takes it.
  const new kept(String this.keptId, {required this.canUndo})
    : isLeaving = false;

  /// The phone keeps it under [keptId] and sends it right now: the screens
  /// show it at once, and the user is only told if the server does not take
  /// it.
  const new leaving(String this.keptId) : canUndo = false, isLeaving = true;

  /// The id of the change kept on the phone, `null` when the server has it.
  final String? keptId;

  /// Whether it can still be taken back: it never left the phone.
  final bool canUndo;

  /// Whether it is on its way to a server that can be reached: nothing to
  /// tell the user about.
  final bool isLeaving;

  /// Whether the phone keeps it.
  bool get isKept => keptId != null;
}

/// Makes a change of the user: on the server when it can be reached, kept on
/// the phone when it cannot and the server said it takes that kind late.
final class MakeChange {
  /// Creates the use case.
  const new(this._changes);

  final WaitingChangesRepository _changes;

  /// Makes [change]. While [offline], it is kept without trying; else
  /// [attempt] asks the server as ever, and the change is only kept when no
  /// answer came: what the server refuses is told at once.
  Future<Result<Made, Failure>> call(
    WaitingChange change, {
    required bool offline,
    required Future<Result<void, Failure>> Function() attempt,
  }) async {
    final keeps = (await _changes.kinds()).contains(change.change.kind);
    if (offline && keeps) return Ok(await keep(change));
    final result = await attempt();
    if (result is Ok) await _settle(change);
    return switch (result) {
      Ok() => const Ok(Made.saved()),
      // It may have reached the server: sent again under its id, a value
      // that is already there changes nothing.
      Err(failure: NetworkFailure()) when keeps => Ok(
        await keep(change.copyWith(left: true)),
      ),
      Err(:final failure) => Err(failure),
    };
  }

  /// The server has [change], made on what it holds now: what the phone
  /// kept for the same target is behind it. Sent later, it would come back as
  /// a choice made meanwhile; left above the cache, it would hide the new
  /// value.
  Future<void> _settle(WaitingChange change) async {
    if (change.change.adds) return;
    await _changes.remove([
      for (final kept in await _changes.all())
        if (kept.target == change.target && kept.userId == change.userId)
          kept.id,
    ]);
  }

  /// Keeps [change] with the others, and forgets what it makes pointless.
  Future<Made> keep(WaitingChange change) async {
    Made? made;
    while (made == null) {
      switch (mergeChange(await _changes.all(), change)) {
        case Added(:final change):
          await _changes.add(change);
          made = Made.kept(change.id, canUndo: !change.left);
        // The earlier one may leave for the server meanwhile: it is then
        // followed, not rewritten.
        case Replaced(:final change):
          if (await _changes.replaceUnsent(change)) {
            made = Made.kept(change.id, canUndo: !change.left);
          }
        case Removed(:final id):
          if (await _changes.removeUnsent(id)) {
            made = Made.kept(id, canUndo: false);
          }
      }
    }
    await _changes.remove(staleReturned(await _changes.all()));
    return made;
  }

  /// Takes back the change kept under [id], unless it may have reached the
  /// server; tells whether it did.
  Future<bool> undo(String id) => _changes.removeUnsent(id);
}
