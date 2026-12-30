import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';

/// Sends what the phone kept, in the order it was made, one change at a
/// time.
final class SendWaitingChanges {
  /// Creates the use case.
  const new(this._changes, this._sender);

  /// How many times the server may fail on a change before the user is told.
  static const maxAttempts = 3;

  final WaitingChangesRepository _changes;
  final ChangeSender _sender;

  /// Sends the changes of [userId], the user signed in now.
  ///
  /// * Taken: the change stays above the cache until a sync brings what the
  ///   server made of it.
  /// * Not taken: it comes back, for the user to be told.
  /// * No network: it waits, and so do those after it.
  /// * The server fails: it waits, with the later changes about the same
  ///   thing; the others go on. The third time, it comes back, and the next
  ///   one of its target takes its place.
  ///
  /// Tells whether the server could be reached: `false` when a change waits
  /// for the network.
  Future<bool> call(String? userId) async {
    final held = <String>{};
    for (final listed in await _changes.all()) {
      if (listed.state != .waiting || held.contains(listed.about)) continue;
      // Kept by someone else: never sent as this user.
      if (listed.userId != userId) return true;
      final change = await _changes.leave(listed.id);
      if (change == null) continue;
      switch (await _sender.send(change)) {
        case Ok(value: .applied):
          await _changes.mark(change.id, state: .sent, word: .applied);
        case Ok(value: .notYours):
          await _changes.remove([change.id]);
        case Ok(value: final word):
          await _changes.mark(change.id, state: .returned, word: word);
        case Err(failure: NetworkFailure()):
          await _changes.mark(change.id, state: .waiting);
          return false;
        case Err():
          final attempts = change.attempts + 1;
          if (attempts < maxAttempts) {
            await _changes.mark(change.id, state: .waiting, attempts: attempts);
            held.add(change.about);
          } else if (change.isTold) {
            await _changes.mark(
              change.id,
              state: .returned,
              word: .failed,
              attempts: attempts,
            );
            await _handOver(change);
          } else {
            await _changes.remove([change.id]);
          }
      }
    }
    return true;
  }

  /// The change after [failed] on the same target was made on what that one
  /// would have left: it is now made on what that one was made on.
  Future<void> _handOver(WaitingChange failed) async {
    final next = (await _changes.all())
        .where((c) => c.state == .waiting && c.target == failed.target)
        .firstOrNull;
    if (next == null) return;
    final change = switch ((failed.change, next.change)) {
      (final PartsChange failed, final PartsChange next)
          when next.seen != null =>
        next.withSeen(failed.seen),
      (final BalanceChange failed, final BalanceChange next)
          when next.seenCents != null =>
        next.withSeen(failed.seenCents),
      (final ShareChange failed, final ShareChange next)
          when next.seen != null =>
        next.withSeen(failed.seen),
      _ => null,
    };
    if (change == null) return;
    final handed = next.copyWith(change: change);
    // The user may be changing it right now: then it is merged, never
    // rewritten behind them.
    if (next.left) {
      await _changes.replace(handed);
    } else {
      await _changes.replaceUnsent(handed);
    }
  }
}
