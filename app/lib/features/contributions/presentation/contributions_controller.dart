import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/data/contributions_data_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/repositories/contributions_repository.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'contributions_controller.g.dart';

/// Changes to the contributions of the group shown, which tell whether they
/// worked; the error of the state is a [Failure].
@riverpod
class ContributionsController extends _$ContributionsController {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  /// Runs [change] on the group shown, then fetches the requests and the
  /// contributions again. A failure there stays silent: the change was sent,
  /// and the next sync tells.
  Future<bool> _change(
    Future<Result<void, Failure>> Function(
      ContributionsRepository contributions,
      String spaceId,
    )
    change,
  ) async {
    final space = ref.read(currentSpaceProvider).value;
    final month = ref.read(currentBudgetMonthProvider);
    if (space == null || month == null || state.isLoading) return false;
    final contributions = ref.read(contributionsRepositoryProvider);
    final sharing = ref.read(sharingRepositoryProvider);
    state = const AsyncLoading();
    final result = await change(contributions, space.id);
    if (result.isOk) {
      await (
        contributions.refresh(space.id, month),
        sharing.refresh(space.id),
      ).wait;
    }
    if (!ref.mounted) return result.isOk;
    state = switch (result) {
      Ok() => const AsyncData(null),
      Err(:final failure) => AsyncError(failure, StackTrace.current),
    };
    return result.isOk;
  }

  /// Proposes that each member pays their part of [need] on [dueDay] every
  /// month.
  Future<bool> propose({
    required ContributionMode mode,
    required Money need,
    required int dueDay,
    required Map<String, Money> shares,
  }) => _change(
    (contributions, spaceId) => contributions.propose(
      spaceId,
      mode: mode,
      need: need,
      dueDay: dueDay,
      shares: shares,
    ),
  );

  /// Proposes to ask for nothing any more.
  Future<bool> stop() =>
      _change((contributions, spaceId) => contributions.stop(spaceId));

  /// Says who sent the transfer [transactionId], `null` when it is not a
  /// contribution.
  Future<bool> setSender(String transactionId, String? userId) => _change(
    (contributions, _) => contributions.setSender(transactionId, userId),
  );
}
