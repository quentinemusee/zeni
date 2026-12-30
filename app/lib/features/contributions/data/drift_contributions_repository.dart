import 'dart:convert';

import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/data/contributions_dtos.dart';
import 'package:zeni/features/contributions/data/contributions_remote_data_source.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/domain/repositories/contributions_repository.dart';

/// [ContributionsRepository] backed by the drift cache and Supabase.
class DriftContributionsRepository implements ContributionsRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final ContributionsRemoteDataSource _remote;

  static const Map<String, TransferOrigin> _origins = {
    'known': TransferOrigin.member,
    'rejected': TransferOrigin.elsewhere,
    'unknown': TransferOrigin.unknown,
    'uncounted': TransferOrigin.uncounted,
  };

  @override
  Stream<Contributions?> watch(String spaceId) =>
      (_database.select(
        _database.contributionsTable,
      )..where((row) => row.spaceId.equals(spaceId))).watchSingleOrNull().map(
        (row) => row == null
            ? null
            : _contributions(
                ContributionsDto.fromJson(
                  jsonDecode(row.content) as Map<String, Object?>,
                ),
              ),
      );

  @override
  Future<Result<void, Failure>> refresh(String spaceId, BudgetMonth month) =>
      guardRemote(() async {
        final dto = await _remote.fetch(spaceId, month.key);
        if (dto == null) return;
        await _database
            .into(_database.contributionsTable)
            .insertOnConflictUpdate(
              ContributionsTableCompanion.insert(
                spaceId: spaceId,
                content: jsonEncode(dto),
              ),
            );
      });

  @override
  Future<Result<void, Failure>> propose(
    String spaceId, {
    required ContributionMode mode,
    required Money need,
    required int dueDay,
    required Map<String, Money> shares,
  }) => guardRemote(
    () => _remote.call('propose_contributions', {
      'p_space_id': spaceId,
      'p_mode': contributionModes.entries
          .firstWhere((entry) => entry.value == mode)
          .key,
      'p_need_cents': need.cents,
      'p_due_day': dueDay,
      if (mode == ContributionMode.custom)
        'p_shares': {
          for (final MapEntry(:key, :value) in shares.entries) key: value.cents,
        },
    }),
  );

  @override
  Future<Result<void, Failure>> stop(String spaceId) => guardRemote(
    () => _remote.call('stop_contributions', {'p_space_id': spaceId}),
  );

  @override
  Future<Result<void, Failure>> setSender(
    String transactionId,
    String? userId,
  ) => guardRemote(
    () => _remote.call('set_contribution', {
      'p_transaction_id': transactionId,
      'p_user_id': userId,
    }),
  );

  static BudgetMonth _month(DateTime key) => BudgetMonth(key.year, key.month);

  static Contributions _contributions(ContributionsDto dto) => Contributions(
    plans: [
      for (final plan in dto.plans)
        (
          from: _month(plan.validFrom),
          plan: ContributionPlan.fromState(plan.toJson()),
        ),
    ],
    need: [
      for (final item in dto.need)
        // A later server may count more.
        if (NeedKind.values.asNameMap()[item.kind] case final kind?)
          (
            kind: kind,
            itemId: item.itemId,
            amount: Money(item.amountCents, Currency.fromCode(item.currency)),
          ),
    ],
    members: [
      for (final part in dto.members)
        if (Currency.fromCode(part.currency) case final currency)
          MemberContribution(
            month: _month(part.month),
            userId: part.userId,
            expected: part.expectedCents == null
                ? null
                : Money(part.expectedCents!, currency),
            received: Money(part.receivedCents, currency),
            extra: Money(part.extraCents, currency),
            dueOn: part.dueOn,
            arrivedOn: part.arrivedOn,
            isLate: part.isLate,
          ),
    ],
    transfers: {
      for (final transfer in dto.transfers)
        if (_origins[transfer.status] case final origin?)
          transfer.transactionId: (
            transactionId: transfer.transactionId,
            origin: origin,
            userId: transfer.userId,
            month: transfer.month == null ? null : _month(transfer.month!),
            isExtra: transfer.exceptional,
          ),
    },
  );
}
