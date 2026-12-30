import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/sharing/data/sharing_remote_data_source.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/common_account.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/spaces/data/space_dto.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// [SharingRepository] backed by the drift cache and Supabase.
class DriftSharingRepository implements SharingRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final SharingRemoteDataSource _remote;

  /// The Postgres name of [kind].
  static String kindName(SpaceRequestKind kind) => switch (kind) {
    SpaceRequestKind.combinedView => 'combined_view',
    SpaceRequestKind.expenseMode => 'expense_mode',
    SpaceRequestKind.budget => 'budget',
    SpaceRequestKind.provision => 'provision',
    SpaceRequestKind.rule => 'rule',
    SpaceRequestKind.expenseSplit => 'expense_split',
    SpaceRequestKind.contributionPlan => 'contribution_plan',
    SpaceRequestKind.mainCurrency => 'main_currency',
    SpaceRequestKind.accountMerge => 'account_merge',
  };

  @override
  Stream<List<SpaceMember>> watchMembers(String spaceId) =>
      (_database.select(_database.spaceMembersTable)
            ..where((row) => row.spaceId.equals(spaceId))
            ..orderBy([(row) => OrderingTerm.asc(row.joinedAt)]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                SpaceMember(
                  userId: row.userId,
                  displayName: row.displayName,
                  avatarUrl: row.avatarUrl,
                  isOwner: row.isOwner,
                  trustAll: row.trustAll,
                  joinedAt: row.joinedAt,
                  income: row.monthlyIncomeCents == null
                      ? null
                      : Money.eur(row.monthlyIncomeCents!),
                ),
            ],
          );

  @override
  Stream<List<SpaceRequest>> watchRequests(String spaceId) =>
      (_database.select(_database.spaceRequestsTable)
            ..where((row) => row.spaceId.equals(spaceId))
            ..orderBy([(row) => OrderingTerm.desc(row.createdAt)]))
          .watch()
          .map((rows) => [for (final row in rows) ?_request(row)]);

  /// The request of [row], `null` when it is about something that this version
  /// of the app does not know.
  SpaceRequest? _request(SpaceRequestRow row) {
    final kind = SpaceRequestKind.values
        .where((kind) => kindName(kind) == row.kind)
        .firstOrNull;
    return kind == null
        ? null
        : SpaceRequest(
            id: row.id,
            spaceId: row.spaceId,
            kind: kind,
            payload: jsonDecode(row.payload) as Map<String, Object?>,
            previous: row.previous == null
                ? null
                : jsonDecode(row.previous!) as Map<String, Object?>,
            status: SpaceRequestStatus.values.byName(row.status),
            createdBy: row.createdBy,
            decidedBy: row.decidedBy,
            createdAt: row.createdAt,
            votes: (jsonDecode(row.votes) as Map<String, Object?>).map(
              (user, accepted) => MapEntry(user, accepted! as bool),
            ),
          );
  }

  @override
  Stream<Map<AccountVisibilityKey, AccountVisibility>> watchVisibilities() =>
      _database
          .select(_database.accountVisibilitiesTable)
          .watch()
          .map(
            (rows) => {
              for (final row in rows)
                (accountId: row.accountId, spaceId: row.spaceId):
                    AccountVisibility.values.byName(row.level),
            },
          );

  @override
  Stream<List<AccountSource>> watchAccountSources() => _database
      .select(_database.accountSourcesTable)
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            (accountId: row.accountId, ownerId: row.ownerId),
        ],
      );

  @override
  Future<Result<void, Failure>> refresh(String spaceId) =>
      guardRemote(() async {
        final (members, requests, visibilities, sources) = await (
          _remote.fetchMembers(spaceId),
          _remote.fetchRequests(spaceId),
          _remote.fetchVisibilities(),
          _remote.fetchAccountSources(),
        ).wait;
        await _database.transaction(() async {
          await (_database.delete(
            _database.spaceMembersTable,
          )..where((row) => row.spaceId.equals(spaceId))).go();
          await (_database.delete(
            _database.spaceRequestsTable,
          )..where((row) => row.spaceId.equals(spaceId))).go();
          await _database.delete(_database.accountVisibilitiesTable).go();
          await _database.delete(_database.accountSourcesTable).go();
          await _database.batch(
            (batch) => batch
              ..insertAll(_database.spaceMembersTable, [
                for (final dto in members)
                  SpaceMembersTableCompanion.insert(
                    spaceId: spaceId,
                    userId: dto.userId,
                    displayName: dto.displayName,
                    avatarUrl: Value(dto.avatarUrl),
                    isOwner: dto.role == 'owner',
                    trustAll: dto.trustAll,
                    joinedAt: dto.joinedAt,
                    monthlyIncomeCents: Value(dto.monthlyIncomeCents),
                  ),
              ])
              ..insertAll(_database.spaceRequestsTable, [
                for (final dto in requests)
                  SpaceRequestsTableCompanion.insert(
                    id: dto.id,
                    spaceId: dto.spaceId,
                    kind: dto.kind,
                    payload: jsonEncode(dto.payload),
                    previous: Value(
                      dto.previous == null ? null : jsonEncode(dto.previous),
                    ),
                    status: dto.status,
                    createdBy: Value(dto.createdBy),
                    decidedBy: Value(dto.decidedBy),
                    createdAt: dto.createdAt,
                    votes: jsonEncode({
                      for (final vote in dto.votes) vote.userId: vote.accepted,
                    }),
                  ),
              ])
              ..insertAll(_database.accountSourcesTable, [
                for (final dto in sources)
                  AccountSourcesTableCompanion.insert(
                    accountId: dto.accountId,
                    ownerId: dto.ownerId,
                  ),
              ], mode: InsertMode.insertOrIgnore)
              ..insertAll(_database.accountVisibilitiesTable, [
                for (final dto in visibilities)
                  AccountVisibilitiesTableCompanion.insert(
                    accountId: dto.accountId,
                    spaceId: dto.spaceId,
                    level: dto.level,
                  ),
              ]),
          );
        });
      });

  @override
  Future<Result<String, Failure>> createSharedSpace(String name) => guardRemote(
    () => _remote.call<String>('create_shared_space', {'p_name': name}),
  );

  @override
  Future<Result<void, Failure>> renameSpace(String spaceId, String name) =>
      guardRemote(
        () => _remote.call<void>('rename_space', {
          'p_space_id': spaceId,
          'p_name': name,
        }),
      );

  @override
  Future<Result<String, Failure>> createInvitation(String spaceId) =>
      guardRemote(
        () => _remote.call<String>('create_space_invitation', {
          'p_space_id': spaceId,
        }),
      );

  @override
  Future<Result<InvitationPreview, Failure>> previewInvitation(String token) =>
      guardRemote(() async {
        final dto = await _remote.previewInvitation(token);
        return InvitationPreview(
          spaceId: dto.spaceId,
          spaceName: dto.spaceName,
          invitedBy: dto.invitedBy,
          memberCount: dto.memberCount,
          isMember: dto.isMember,
        );
      });

  @override
  Future<Result<String, Failure>> acceptInvitation(String token) => guardRemote(
    () => _remote.call<String>('accept_space_invitation', {'p_token': token}),
  );

  @override
  Future<Result<void, Failure>> leaveSpace(String spaceId) => guardRemote(
    () => _remote.call<void>('leave_space', {'p_space_id': spaceId}),
  );

  @override
  Future<Result<void, Failure>> setVisibility({
    required String accountId,
    required String spaceId,
    required AccountVisibility? level,
  }) => guardRemote(
    () => _remote.call<void>('set_account_visibility', {
      'p_account_id': accountId,
      'p_space_id': spaceId,
      'p_level': level?.name,
    }),
  );

  @override
  Future<Result<void, Failure>> moveAccount(String accountId, String spaceId) =>
      guardRemote(
        () => _remote.call<void>('move_account', {
          'p_account_id': accountId,
          'p_space_id': spaceId,
        }),
      );

  @override
  Future<Result<String, Failure>> shareAccount(
    String accountId,
    String spaceId,
  ) => guardRemote(
    () => _remote.call<String>('share_account', {
      'p_account_id': accountId,
      'p_space_id': spaceId,
    }),
  );

  @override
  Future<Result<void, Failure>> mergeCommonAccount(
    String accountId,
    String intoId,
  ) => guardRemote(
    () => _remote.call<void>('merge_common_account', {
      'p_account_id': accountId,
      'p_into': intoId,
    }),
  );

  @override
  Future<Result<void, Failure>> unshareAccount(String accountId) => guardRemote(
    () => _remote.call<void>('unshare_account', {'p_account_id': accountId}),
  );

  @override
  Future<Result<void, Failure>> setTrustAll(
    String spaceId, {
    required bool trust,
  }) => guardRemote(
    () => _remote.call<void>('set_trust_all', {
      'p_space_id': spaceId,
      'p_trust': trust,
    }),
  );

  @override
  Future<Result<void, Failure>> setCombinedView(
    String spaceId, {
    required bool enabled,
  }) => guardRemote(
    () => _remote.call<void>('set_combined_view', {
      'p_space_id': spaceId,
      'p_enabled': enabled,
    }),
  );

  @override
  Future<Result<void, Failure>> setExpenseMode(
    String spaceId,
    SharedExpenseMode mode,
  ) => guardRemote(
    () => _remote.call<void>('set_shared_expense_mode', {
      'p_space_id': spaceId,
      'p_mode': mode.dbName,
    }),
  );

  @override
  Future<Result<void, Failure>> setExpenseSplit(
    String spaceId,
    Map<String, int>? split,
  ) => guardRemote(
    () => _remote.call<void>('set_expense_split', {
      'p_space_id': spaceId,
      'p_split': split,
    }),
  );

  @override
  Future<Result<void, Failure>> setMainCurrency(
    String spaceId,
    Currency? currency,
  ) => guardRemote(
    () => _remote.call<void>('set_space_currency', {
      'p_space_id': spaceId,
      'p_currency': currency?.code,
    }),
  );

  @override
  Future<Result<void, Failure>> respond(
    String requestId, {
    required bool accept,
  }) => guardRemote(
    () => _remote.call<void>('respond_to_request', {
      'p_request_id': requestId,
      'p_accept': accept,
    }),
  );

  @override
  Future<Result<void, Failure>> cancel(String requestId) => guardRemote(
    () => _remote.call<void>('cancel_request', {'p_request_id': requestId}),
  );

  @override
  Future<Result<void, Failure>> revert(String requestId) => guardRemote(
    () => _remote.call<void>('revert_request', {'p_request_id': requestId}),
  );
}
