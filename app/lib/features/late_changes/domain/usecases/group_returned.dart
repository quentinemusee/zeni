import 'package:meta/meta.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';

/// What the user is told about changes the server did not take.
@immutable
final class ReturnedCard {
  /// Creates a card.
  const new(this.word, this.changes);

  /// Why they came back.
  final ChangeWord word;

  /// The changes it is about: several only for transactions that are gone.
  final List<WaitingChange> changes;

  /// The change it is about, when there is only one; the first one else.
  WaitingChange get first => changes.first;
}

/// The cards for the changes of [queue] that came back, in the order they
/// were made. Transactions that are gone share one card: there is nothing
/// to choose, only to sort again.
List<ReturnedCard> groupReturned(List<WaitingChange> queue) {
  final returned = [
    for (final change in queue)
      if (change.state == .returned) change,
  ];
  final gone = [
    for (final change in returned)
      if (change.word == .goneTransaction) change,
  ];
  return [
    for (final change in returned)
      if (change.word != .goneTransaction)
        ReturnedCard(change.word ?? .failed, [change])
      else if (change == gone.first)
        ReturnedCard(.goneTransaction, gone),
  ];
}
