import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/late_changes/data/late_changes_remote_data_source.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';

/// [ChangeSender] through Supabase. A change is never sent through the
/// functions the app uses online: they would take it twice.
class SupabaseChangeSender implements ChangeSender {
  /// Creates the sender.
  new(this._remote);

  final LateChangesRemoteDataSource _remote;

  @override
  Future<Result<ChangeWord, Failure>> send(WaitingChange waiting) =>
      guardRemote(() async {
        final WaitingChange(:id, :userId, :madeAt) = waiting;
        final String word;
        switch (waiting.change) {
          case final SortChange change:
            word = await _remote.sort(id, userId, change);
          case final SplitChange change:
            word = await _remote.split(id, userId, change);
          case final BalanceChange change:
            word = await _remote.balance(id, userId, change, madeAt);
          case final ShareChange change:
            word = await _remote.share(id, userId, change);
          case final SettleChange change:
            word = await _remote.settle(id, userId, change);
          case final ReadChange change:
            await _remote.read(change);
            word = ChangeWord.applied.wire;
          case LostChanges():
            word = ChangeWord.lost.wire;
        }
        // A word of a later server: the change waits, it is not dropped.
        return ChangeWord.of(word) ??
            (throw FormatException('Unknown answer', word));
      });
}
