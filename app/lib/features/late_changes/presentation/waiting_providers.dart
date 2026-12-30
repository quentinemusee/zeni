import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/group_returned.dart';
import 'package:zeni/features/late_changes/domain/usecases/lay_over.dart';

part 'waiting_providers.g.dart';

/// Every change kept on the phone, in the order it was made.
@riverpod
Stream<List<WaitingChange>> waitingChanges(Ref ref) =>
    ref.watch(authUserIdProvider) == null
    ? Stream.value(const [])
    : ref.watch(waitingChangesRepositoryProvider).watch();

/// The changes the user is told are not saved yet, in the order they were
/// made.
@riverpod
List<WaitingChange> waitingList(Ref ref) => [
  for (final change
      in ref.watch(waitingChangesProvider).value ?? const <WaitingChange>[])
    if (change.isLive && change.isTold) change,
];

/// What shows the "not saved yet" mark: the ids of the transactions and of
/// the accounts a change waits for.
@riverpod
Set<String> waitingTargets(Ref ref) => targetsOf(
  ref.watch(waitingChangesProvider).value ?? const <WaitingChange>[],
);

/// Whether the figures of [spaceId] lack a change kept on the phone.
@riverpod
bool figuresLack(Ref ref, String spaceId) => touchedSpaces(
  ref.watch(waitingChangesProvider).value ?? const <WaitingChange>[],
).contains(spaceId);

/// What the user has to be told about changes the server did not take.
@riverpod
List<ReturnedCard> returnedCards(Ref ref) => groupReturned(
  ref.watch(waitingChangesProvider).value ?? const <WaitingChange>[],
);

/// The kinds of change the server said it takes late: only those are kept
/// without a connection. None for a server that does not say.
@Riverpod(keepAlive: true)
Stream<Set<ChangeKind>> offlineKinds(Ref ref) =>
    ref.watch(waitingChangesRepositoryProvider).watchKinds();
