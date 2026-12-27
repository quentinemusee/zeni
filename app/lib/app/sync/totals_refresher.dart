import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/data/contributions_data_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'totals_refresher.g.dart';

/// Fetches again the figures the server computes (what is available, the
/// budgets, the goals) once something they depend on changed.
@Riverpod(keepAlive: true)
class TotalsRefresher extends _$TotalsRefresher {
  /// How long [soon] waits: sorting ten transactions in a row asks once.
  static const patience = Duration(milliseconds: 800);

  Timer? _timer;

  /// Why the last ones could not be fetched, `null` when they were.
  @override
  Failure? build() {
    // Nothing is known yet about the figures of the next user.
    ref
      ..watch(authUserIdProvider)
      ..onDispose(() => _timer?.cancel());
    return null;
  }

  /// Fetches them for the space shown: the current month and the one of the
  /// budget screen. Returns why it failed, `null` when it worked.
  Future<Failure?> now() async {
    _timer?.cancel();
    final spaces = await _spaces();
    if (!ref.mounted) return null;
    final space = _shown(spaces);
    if (space == null) return null;
    final failure = await _fetch(space, ref.read(shownBudgetMonthProvider));
    if (ref.mounted) state = failure;
    return failure;
  }

  /// Fetches them for the current month of the other spaces: they show at
  /// once when the user goes there, even without a network.
  Future<Failure?> others() async {
    final spaces = await _spaces();
    if (!ref.mounted) return null;
    final shown = _shown(spaces);
    final failures = await Future.wait([
      for (final space in spaces)
        if (space.id != shown?.id) _fetch(space, null),
    ]);
    return failures.nonNulls.firstOrNull;
  }

  // Straight from the cache: right after the first sync, the providers may
  // not know the spaces yet.
  Future<List<Space>> _spaces() =>
      ref.read(spacesRepositoryProvider).watchSpaces().first;

  Space? _shown(List<Space> spaces) =>
      shownSpace(spaces, ref.read(selectedSpaceIdProvider));

  Future<Failure?> _fetch(Space space, BudgetMonth? shown) async {
    final current = BudgetMonth.containing(
      ref.read(clockProvider),
      startDay: space.budgetMonthStartDay,
    );
    final budgets = ref.read(budgetsRepositoryProvider);
    final results = await Future.wait([
      for (final month in {current, ?shown}) budgets.refresh(space.id, month),
      ref.read(provisionsRepositoryProvider).refresh(space.id, current),
      if (!space.isPersonal)
        ref.read(contributionsRepositoryProvider).refresh(space.id, current),
    ]);
    return results.map((result) => result.failureOrNull).nonNulls.firstOrNull;
  }

  /// Fetches them in a moment, together with what changes until then. A
  /// failure stays silent: the change itself was saved, and the next sync
  /// tells.
  void soon() {
    _timer?.cancel();
    _timer = Timer(patience, () => unawaited(now()));
  }
}
