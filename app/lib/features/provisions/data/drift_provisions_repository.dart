import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/provisions/data/provisions_remote_data_source.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';

/// [ProvisionsRepository] backed by the drift cache and Supabase. Every
/// amount is computed by the server.
class DriftProvisionsRepository implements ProvisionsRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final ProvisionsRemoteDataSource _remote;

  static Money _money(int cents, String currency) =>
      Money(cents, Currency.fromCode(currency));

  /// `MM-DD,MM-DD` for the cache.
  static String encodeDueDates(List<DueDate> dates) => [
    for (final date in dates)
      [
        date.month.toString().padLeft(2, '0'),
        date.day.toString().padLeft(2, '0'),
      ].join('-'),
  ].join(',');

  /// The due dates of [encodeDueDates].
  static List<DueDate> decodeDueDates(String text) => [
    for (final part in text.split(','))
      if (part.isNotEmpty)
        DueDate(
          int.parse(part.substring(0, 2)),
          int.parse(part.substring(3, 5)),
        ),
  ];

  @override
  Stream<List<Provision>> watchProvisions(String spaceId) =>
      (_database.select(_database.provisionsTable)
            ..where((table) => table.spaceId.equals(spaceId))
            ..orderBy([
              (table) => OrderingTerm.asc(table.name),
              (table) => OrderingTerm.asc(table.id),
            ]))
          .watch()
          .map((rows) => [for (final row in rows) _provision(row)]);

  static Provision _provision(ProvisionRow row) => Provision(
    id: row.id,
    name: row.name,
    amount: _money(row.amountCents, row.currency),
    categoryId: row.categoryId,
    matchPattern: row.matchPattern,
    tolerancePercent: row.tolerancePercent,
    dueDates: decodeDueDates(row.dueDates),
    share: _money(row.shareCents, row.currency),
    reserved: _money(row.reservedCents, row.currency),
    upcoming: row.nextDueOn == null
        ? null
        : UpcomingOccurrence(
            dueOn: row.nextDueOn!,
            monthsLeft: row.nextMonthsLeft ?? 0,
            reserved: _money(row.nextReservedCents ?? 0, row.currency),
          ),
    lastPaid: row.lastDueOn == null || row.lastTransactionId == null
        ? null
        : PaidOccurrence(
            dueOn: row.lastDueOn!,
            transactionId: row.lastTransactionId!,
            paid: _money(row.lastPaidCents ?? 0, row.currency),
            shortfall: _money(row.lastShortfallCents ?? 0, row.currency),
          ),
  );

  @override
  Stream<List<RecurringSeries>> watchRecurring(String spaceId) =>
      (_database.select(_database.recurringSeriesTable)
            ..where((table) => table.spaceId.equals(spaceId))
            ..orderBy([(table) => OrderingTerm.asc(table.position)]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                RecurringSeries(
                  signature: row.signature,
                  accountId: row.accountId,
                  amount: _money(row.amountCents, row.currency),
                  lastBookedOn: row.lastBookedOn,
                  nextDueOn: row.nextDueOn,
                  expected: row.expected,
                ),
            ],
          );

  @override
  Stream<List<BalanceHeader>> watchHeader(String spaceId) =>
      (_database.select(_database.balanceHeadersTable)
            ..where((table) => table.spaceId.equals(spaceId))
            ..orderBy([(table) => OrderingTerm.asc(table.currency)]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                BalanceHeader(
                  balance: _money(row.balanceCents, row.currency),
                  reserved: _money(row.reservedCents, row.currency),
                  plannedOut: _money(row.plannedOutCents, row.currency),
                  plannedIn: _money(row.plannedInCents, row.currency),
                  available: _money(row.availableCents, row.currency),
                  monthEnd: _money(row.monthEndCents, row.currency),
                ),
            ],
          );

  @override
  Stream<Map<String, String>> watchLinks(String spaceId) =>
      (_database.select(
        _database.provisionLinksTable,
      )..where((table) => table.spaceId.equals(spaceId))).watch().map(
        (rows) => {for (final row in rows) row.transactionId: row.provisionId},
      );

  @override
  Future<Result<void, Failure>> refresh(String spaceId, BudgetMonth month) =>
      guardRemote(() async {
        final (provisions, recurring, header) = await (
          _remote.fetchProvisions(spaceId, month.key),
          _remote.fetchRecurring(spaceId),
          _remote.fetchHeader(spaceId),
        ).wait;
        final matches = await _remote.fetchMatches([
          for (final dto in provisions) dto.provisionId,
        ]);
        await _database.transaction(() async {
          await (_database.delete(
            _database.provisionsTable,
          )..where((table) => table.spaceId.equals(spaceId))).go();
          await (_database.delete(
            _database.recurringSeriesTable,
          )..where((table) => table.spaceId.equals(spaceId))).go();
          await (_database.delete(
            _database.balanceHeadersTable,
          )..where((table) => table.spaceId.equals(spaceId))).go();
          await (_database.delete(
            _database.provisionLinksTable,
          )..where((table) => table.spaceId.equals(spaceId))).go();
          await _database.batch((batch) {
            batch
              ..insertAll(_database.provisionsTable, [
                for (final dto in provisions)
                  ProvisionsTableCompanion.insert(
                    id: dto.provisionId,
                    spaceId: spaceId,
                    name: dto.name,
                    currency: dto.currency,
                    amountCents: dto.amountCents,
                    categoryId: Value(dto.categoryId),
                    matchPattern: Value(dto.matchPattern),
                    tolerancePercent: dto.matchTolerancePercent,
                    dueDates: encodeDueDates([
                      for (final date in dto.dueDates) DueDate.of(date),
                    ]),
                    shareCents: dto.shareCents,
                    reservedCents: dto.reservedCents,
                    nextDueOn: Value(dto.nextDueOn),
                    nextMonthsLeft: Value(dto.nextMonthsLeft),
                    nextReservedCents: Value(dto.nextReservedCents),
                    lastDueOn: Value(dto.lastDueOn),
                    lastTransactionId: Value(dto.lastTransactionId),
                    lastPaidCents: Value(dto.lastPaidCents),
                    lastShortfallCents: Value(dto.lastShortfallCents),
                  ),
              ])
              ..insertAll(_database.recurringSeriesTable, [
                for (final (position, dto) in recurring.indexed)
                  RecurringSeriesTableCompanion.insert(
                    spaceId: spaceId,
                    position: position,
                    signature: dto.signature,
                    accountId: dto.accountId,
                    currency: dto.currency,
                    amountCents: dto.amountCents,
                    lastBookedOn: dto.lastBookedOn,
                    nextDueOn: dto.nextDueOn,
                    expected: dto.expected,
                  ),
              ])
              ..insertAll(_database.balanceHeadersTable, [
                for (final dto in header)
                  BalanceHeadersTableCompanion.insert(
                    spaceId: spaceId,
                    currency: dto.currency,
                    balanceCents: dto.balanceCents,
                    reservedCents: dto.reservedCents,
                    plannedOutCents: dto.plannedOutCents,
                    plannedInCents: dto.plannedInCents,
                    availableCents: dto.availableCents,
                    monthEndCents: dto.monthEndCents,
                  ),
              ])
              ..insertAll(_database.provisionLinksTable, [
                for (final dto in matches)
                  ProvisionLinksTableCompanion.insert(
                    spaceId: spaceId,
                    transactionId: dto.transactionId,
                    provisionId: dto.provisionId,
                  ),
              ]);
          });
        });
      });

  @override
  Future<Result<void, Failure>> saveProvision({
    required String spaceId,
    required String name,
    required Money amount,
    required String? categoryId,
    required List<DueDate> dueDates,
    required String? matchPattern,
    required int tolerancePercent,
    String? provisionId,
  }) {
    final fields = <String, Object?>{
      'p_name': name,
      'p_amount_cents': amount.cents,
      'p_category_id': categoryId,
      'p_due_dates': [
        // Any leap year holds every due date.
        for (final date in dueDates)
          BudgetsRemoteDataSource.formatDate(
            DateTime(2000, date.month, date.day),
          ),
      ],
      'p_match_pattern': matchPattern,
      'p_match_tolerance_percent': tolerancePercent,
    };
    return guardRemote(
      () => provisionId == null
          ? _remote.createProvision(spaceId: spaceId, fields: fields)
          : _remote.updateProvision(provisionId: provisionId, fields: fields),
    );
  }

  @override
  Future<Result<void, Failure>> deleteProvision(String provisionId) =>
      guardRemote(() => _remote.deleteProvision(provisionId));

  @override
  Future<Result<void, Failure>> link(
    String transactionId,
    String provisionId,
  ) => guardRemote(() => _remote.link(transactionId, provisionId));

  @override
  Future<Result<void, Failure>> unlink(String transactionId) =>
      guardRemote(() => _remote.unlink(transactionId));
}
