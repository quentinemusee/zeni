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
  const new saved() : keptId = null, canUndo = false;

  /// The phone keeps it under [keptId] until the server takes it.
  const new kept(String this.keptId, {required this.canUndo});

  /// The id of the change kept on the phone, `null` when the server has it.
  final String? keptId;

  /// Whether it can still be taken back: it never left the phone.
  final bool canUndo;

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
    return switch (await attempt()) {
      Ok() => const Ok(Made.saved()),
      // It may have reached the server: sent again under its id, a value
      // that is already there changes nothing.
      Err(failure: NetworkFailure()) when keeps => Ok(
        await keep(change.copyWith(left: true)),
      ),
      Err(:final failure) => Err(failure),
    };
  }

  /// Keeps [change] with the others, and forgets what it makes pointless.
  Future<Made> keep(WaitingChange change) async {
    final Made made;
    switch (mergeChange(await _changes.all(), change)) {
      case Added(:final change):
        await _changes.add(change);
        made = Made.kept(change.id, canUndo: !change.left);
      case Replaced(:final change):
        await _changes.replace(change);
        made = Made.kept(change.id, canUndo: !change.left);
      case Removed(:final id):
        await _changes.remove([id]);
        made = Made.kept(id, canUndo: false);
    }
    await _changes.remove(staleReturned(await _changes.all()));
    return made;
  }

  /// Takes back the change kept under [id], unless it may have reached the
  /// server; tells whether it did.
  Future<bool> undo(String id) async {
    final change = (await _changes.all())
        .where((change) => change.id == id)
        .firstOrNull;
    if (change == null || change.left) return false;
    await _changes.remove([id]);
    return true;
  }
}
