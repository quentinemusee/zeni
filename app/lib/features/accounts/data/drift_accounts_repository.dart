import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/streams.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/accounts/data/accounts_remote_data_source.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/lay_over.dart';

/// [AccountsRepository] backed by the drift cache and Supabase.
class DriftAccountsRepository implements AccountsRepository {
  /// Creates the repository.
  new(this._database, this._remote, {this._waiting});

  final AppDatabase _database;
  final AccountsRemoteDataSource _remote;

  /// The changes kept on the phone, to show above what the cache holds;
  /// `null` to read what the server said.
  final Stream<List<WaitingChange>> Function()? _waiting;

  @override
  Stream<List<Account>> watchAccounts() {
    final saved = _database
        .select(_database.accountsTable)
        .watch()
        .map((rows) => [for (final row in rows) row.toEntity()]);
    return switch (_waiting) {
      null => saved,
      final waiting => combineLatest(saved, waiting(), layOverAccounts),
    };
  }

  @override
  Stream<List<BankConnection>> watchConnections() =>
      (_database.select(_database.bankConnectionsTable)
            ..orderBy([(table) => OrderingTerm.asc(table.institutionName)]))
          .watch()
          .map((rows) => [for (final row in rows) row.toEntity()]);

  @override
  Stream<NetWorth> watchNetWorth(String spaceId) {
    final lines = (_database.select(
      _database.netWorthTable,
    )..where((row) => row.spaceId.equals(spaceId))).watch();
    final converted = (_database.select(
      _database.convertedNetWorthTable,
    )..where((row) => row.spaceId.equals(spaceId))).watchSingleOrNull();
    return combineLatest(
      lines,
      converted,
      (lines, converted) => NetWorth([
        for (final row in lines)
          NetWorthLine(
            kind: row.kind,
            balance: Money(row.balanceCents, Currency.fromCode(row.currency)),
            accountCount: row.accountCount,
            expectedBalance: row.expectedBalanceCents == null
                ? null
                : Money(
                    row.expectedBalanceCents!,
                    Currency.fromCode(row.currency),
                  ),
          ),
      ], converted: converted?.toEntity()),
    );
  }

  @override
  Future<Result<void, Failure>> refresh() => guardRemote(() async {
    final (accounts, connections, netWorth, converted) = await (
      _remote.fetchAccounts(),
      _remote.fetchConnections(),
      _remote.fetchNetWorth(),
      _remote.fetchConvertedNetWorth(),
    ).wait;
    // Replace whole sets: a removed account or connection must disappear.
    await _database.transaction(() async {
      await _database.delete(_database.accountsTable).go();
      await _database.delete(_database.bankConnectionsTable).go();
      await _database.delete(_database.netWorthTable).go();
      await _database.delete(_database.convertedNetWorthTable).go();
      await _database.batch((batch) {
        batch
          ..insertAll(_database.accountsTable, [
            for (final dto in accounts)
              AccountsTableCompanion.insert(
                id: dto.id,
                spaceId: dto.ownerSpaceId,
                connectionId: Value(dto.connectionId),
                kind: dto.kind,
                name: dto.name,
                institutionName: Value(dto.institutionName),
                ibanMasked: Value(dto.ibanMasked),
                currency: dto.currency,
                balanceCents: dto.balanceCents,
                balanceAt: Value(dto.balanceAt),
                expectedBalanceCents: Value(dto.expectedBalanceCents),
                isCard: Value(dto.isCard),
              ),
          ])
          ..insertAll(_database.bankConnectionsTable, [
            for (final dto in connections)
              BankConnectionsTableCompanion.insert(
                id: dto.id,
                institutionName: dto.institutionName,
                institutionCountry: dto.institutionCountry,
                consentExpiresAt: dto.consentExpiresAt,
                status: dto.status,
                lastSyncedAt: Value(dto.lastSyncedAt),
              ),
          ])
          ..insertAll(_database.netWorthTable, [
            for (final dto in netWorth)
              NetWorthTableCompanion.insert(
                spaceId: dto.spaceId,
                kind: dto.kind,
                currency: dto.currency,
                balanceCents: dto.balanceCents,
                accountCount: dto.accountCount,
                expectedBalanceCents: Value(dto.expectedBalanceCents),
              ),
          ])
          ..insertAll(_database.convertedNetWorthTable, [
            for (final dto in converted)
              ConvertedNetWorthTableCompanion.insert(
                spaceId: dto.spaceId,
                currency: dto.currency,
                totalCents: dto.totalCents,
                ratesOn: dto.ratesOn,
                leftOut: dto.leftOut.join(','),
              ),
          ]);
      });
    });
  });

  @override
  Future<Result<String, Failure>> createManualAccount({
    required String spaceId,
    required String name,
    required AccountKind kind,
    required Money balance,
    String? institutionName,
  }) => guardRemote(
    () => _remote.createManualAccount(
      spaceId: spaceId,
      name: name,
      kind: kind,
      balanceCents: balance.cents,
      currency: balance.currency.code,
      institutionName: institutionName,
    ),
  );

  @override
  Future<Result<void, Failure>> updateManualAccount({
    required String accountId,
    required String name,
    required AccountKind kind,
    required Money balance,
    String? institutionName,
  }) => guardRemote(
    () => _remote.updateManualAccount(
      accountId: accountId,
      name: name,
      kind: kind,
      balanceCents: balance.cents,
      institutionName: institutionName,
    ),
  );

  @override
  Future<Result<void, Failure>> deleteManualAccount(String accountId) =>
      guardRemote(() => _remote.deleteManualAccount(accountId));

  @override
  Future<Result<void, Failure>> setAccountKind(
    String accountId,
    AccountKind kind,
  ) => guardRemote(() => _remote.setAccountKind(accountId, kind));
}

extension on AccountRow {
  Account toEntity() => Account(
    id: id,
    spaceId: spaceId,
    connectionId: connectionId,
    kind: kind,
    name: name,
    institutionName: institutionName,
    ibanMasked: ibanMasked,
    balance: Money(balanceCents, Currency.fromCode(currency)),
    balanceAt: balanceAt,
    expectedBalance: expectedBalanceCents == null
        ? null
        : Money(expectedBalanceCents!, Currency.fromCode(currency)),
    isCard: isCard,
  );
}

extension on BankConnectionRow {
  BankConnection toEntity() => BankConnection(
    id: id,
    institutionName: institutionName,
    institutionCountry: institutionCountry,
    consentExpiresAt: consentExpiresAt,
    status: status,
    lastSyncedAt: lastSyncedAt,
  );
}

extension on ConvertedNetWorthRow {
  ConvertedNetWorth toEntity() => ConvertedNetWorth(
    total: Money(totalCents, Currency.fromCode(currency)),
    ratesOn: ratesOn,
    leftOut: [
      for (final code in leftOut.split(','))
        if (code.isNotEmpty) Currency.fromCode(code),
    ],
  );
}
