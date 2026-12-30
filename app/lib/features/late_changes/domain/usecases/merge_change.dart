import 'package:meta/meta.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';

/// What keeping one more change does to those already kept.
@immutable
sealed class Merged {
  /// Creates the outcome.
  const new();
}

/// The change goes after the others.
final class Added extends Merged {
  /// Creates the outcome.
  const new(this.change);

  /// The change to keep.
  final WaitingChange change;
}

/// The change takes the place of an earlier one that never left the phone.
final class Replaced extends Merged {
  /// Creates the outcome.
  const new(this.change);

  /// The change to keep, under the id of the earlier one.
  final WaitingChange change;
}

/// The change takes an earlier one back: nothing is left to send.
final class Removed extends Merged {
  /// Creates the outcome.
  const new(this.id);

  /// The change to forget.
  final String id;
}

/// Keeps [next] with the changes of [queue], given in the order they were
/// made.
///
/// Two changes of one target become one as long as the first never left the
/// phone: what the screen showed first, the value chosen last. Going back to
/// what the screen showed leaves nothing. Once the first may have reached the
/// server, the second follows it, made on what the first one leaves. So it
/// does when a change of another target about the same thing came between: a
/// transaction sorted once taken back from a group. What adds something
/// always goes after the others.
Merged mergeChange(List<WaitingChange> queue, WaitingChange next) {
  if (next.change.adds) return Added(next);
  final earlier = queue
      .where((change) => change.isLive && change.target == next.target)
      .lastOrNull;
  if (earlier == null) return Added(next);
  final between = queue
      .skip(queue.indexOf(earlier) + 1)
      .any((change) => change.isLive && change.about == next.about);
  if (earlier.left || between) {
    return Added(next.copyWith(change: _after(earlier.change, next.change)));
  }
  final change = _over(earlier.change, next.change);
  return change == null
      ? Removed(earlier.id)
      : Replaced(
          WaitingChange(
            id: earlier.id,
            userId: next.userId,
            madeAt: next.madeAt,
            change: change,
            left: next.left,
          ),
        );
}

/// [next] once [earlier] is done: the screen showed what that one leaves.
Change _after(Change earlier, Change next) => switch ((earlier, next)) {
  (final PartsChange earlier, final PartsChange next) when next.seen != null =>
    next.withSeen(earlier.wanted),
  (final BalanceChange earlier, final BalanceChange next)
      when next.seenCents != null =>
    next.withSeen(earlier.balance.cents),
  (final ShareChange earlier, final ShareChange next) when next.seen != null =>
    next.withSeen(earlier.wanted),
  _ => next,
};

/// [next] in the place of [earlier]; `null` when it only takes it back.
Change? _over(Change earlier, Change next) {
  switch ((earlier, next)) {
    case (final PartsChange earlier, final PartsChange next):
      final seen = next.seen == null ? null : earlier.seen;
      return seen != null && Change.sameParts(next.wanted, seen)
          ? null
          : next.withSeen(seen);
    case (final BalanceChange earlier, final BalanceChange next):
      final seen = next.seenCents == null ? null : earlier.seenCents;
      return seen == next.balance.cents ? null : next.withSeen(seen);
    case (final ShareChange earlier, final ShareChange next):
      final seen = next.seen == null ? null : earlier.seen;
      return seen != null && next.wanted.sameAs(seen)
          ? null
          : next.withSeen(seen);
    case (final ReadChange earlier, final ReadChange next):
      return next.until.isBefore(earlier.until) ? earlier : next;
    default:
      return next;
  }
}

/// The ids of the changes that came back and that a later change of the same
/// target makes pointless: the user moved on.
List<String> staleReturned(List<WaitingChange> queue) => [
  for (final (index, change) in queue.indexed)
    if (change.state == .returned &&
        !change.change.adds &&
        queue.skip(index + 1).any((later) => later.target == change.target))
      change.id,
];
