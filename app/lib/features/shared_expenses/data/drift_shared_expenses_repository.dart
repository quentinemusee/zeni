import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/streams.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/usecases/lay_over.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_remote_data_source.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';

/// [SharedExpensesRepository] backed by the drift cache and Supabase.
class DriftSharedExpensesRepository implements SharedExpensesRepository {
  /// Creates the repository.
  new(this._database, this._remote, {this._waiting});

  final AppDatabase _database;
  final SharedExpensesRemoteDataSource _remote;

  /// The changes kept on the phone, to show above what the cache holds;
  /// `null` to read what the server said. The balances and the plan never
  /// show them: the server works these out.
  final Stream<List<WaitingChange>> Function()? _waiting;

  /// [saved] with what [layOver] makes of the changes that wait.
  Stream<T> _asLeft<T>(
    Stream<T> saved,
    T Function(T saved, List<WaitingChange> changes) layOver,
  ) => switch (_waiting) {
    null => saved,
    final waiting => combineLatest(saved, waiting(), layOver),
  };

  @override
  Stream<List<SharedExpense>> watchExpenses() {
    final expenses = _database.sharedExpensesTable;
    final shares = _database.expenseSharesTable;
    final query = _database.select(expenses).join([
      leftOuterJoin(
        shares,
        shares.transactionId.equalsExp(expenses.transactionId),
      ),
    ])..orderBy([OrderingTerm.asc(shares.userId)]);
    final saved = query.watch().map((rows) {
      final byId = <String, SharedExpense>{};
      for (final row in rows) {
        final expense = row.readTable(expenses);
        final share = row.readTableOrNull(shares);
        final currency = Currency.fromCode(expense.currency);
        final entry = byId.putIfAbsent(
          expense.transactionId,
          () => (
            transactionId: expense.transactionId,
            spaceId: expense.spaceId,
            amount: Money(expense.amountCents, currency),
            payerId: expense.payerId,
            balanced: expense.balanced,
            shares: <ExpenseShare>[],
          ),
        );
        if (share != null) {
          entry.shares.add((
            userId: share.userId,
            amount: Money(share.amountCents, currency),
          ));
        }
      }
      return byId.values.toList();
    });
    return _asLeft(saved, layOverExpenses);
  }

  @override
  Stream<List<Settlement>> watchSettlements(String spaceId) => _asLeft(
    (_database.select(_database.settlementsTable)
          ..where((row) => row.spaceId.equals(spaceId))
          ..orderBy([(row) => OrderingTerm.desc(row.createdAt)]))
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              (
                id: row.id,
                spaceId: row.spaceId,
                fromUser: row.fromUser,
                toUser: row.toUser,
                amount: Money(row.amountCents, Currency.fromCode(row.currency)),
                transactionId: row.transactionId,
                createdAt: row.createdAt,
              ),
          ],
        ),
    (saved, changes) => layOverSettlements(spaceId, saved, changes),
  );

  @override
  Stream<List<MemberBalance>> watchBalances(String spaceId) =>
      (_database.select(_database.memberBalancesTable)
            ..where((row) => row.spaceId.equals(spaceId))
            ..orderBy([
              (row) => OrderingTerm.asc(row.currency),
              (row) => OrderingTerm.desc(row.netCents),
            ]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                (
                  spaceId: row.spaceId,
                  userId: row.userId,
                  net: Money(row.netCents, Currency.fromCode(row.currency)),
                ),
            ],
          );

  @override
  Stream<List<SettleTransfer>> watchPlan(String spaceId) =>
      (_database.select(_database.settleTransfersTable)
            ..where((row) => row.spaceId.equals(spaceId))
            ..orderBy([
              (row) => OrderingTerm.asc(row.currency),
              (row) => OrderingTerm.desc(row.amountCents),
            ]))
          .watch()
          .map(
            (rows) => [
              for (final row in rows)
                (
                  spaceId: row.spaceId,
                  fromUser: row.fromUser,
                  toUser: row.toUser,
                  amount: Money(
                    row.amountCents,
                    Currency.fromCode(row.currency),
                  ),
                ),
            ],
          );

  @override
  Stream<List<DebtPayment>> watchPayments(String spaceId) =>
      (_database.select(
        _database.settleTransfersTable,
      )..where((row) => row.spaceId.equals(spaceId))).watch().map(
        (rows) => [
          for (final row in rows)
            if (row.paidOn case final paidOn?)
              (
                fromUser: row.fromUser,
                toUser: row.toUser,
                currency: Currency.fromCode(row.currency),
                on: paidOn,
              ),
        ],
      );

  @override
  Future<Result<void, Failure>> refresh(String spaceId) =>
      guardRemote(() async {
        final (expenses, settlements, balances, plan, payments) = await (
          _remote.fetchExpenses(),
          _remote.fetchSettlements(),
          _remote.fetchBalances(spaceId),
          _remote.fetchPlan(spaceId),
          _remote.fetchPayments(spaceId),
        ).wait;
        final paidOn = {
          for (final dto in payments)
            (dto.currency, dto.fromUser, dto.toUser): dto.bookedOn,
        };
        await _database.transaction(() async {
          // Expenses and settlements: the whole visible set, so the ones
          // taken back or of a space left disappear.
          await _database.delete(_database.sharedExpensesTable).go();
          await _database.delete(_database.expenseSharesTable).go();
          await _database.delete(_database.settlementsTable).go();
          await (_database.delete(
            _database.memberBalancesTable,
          )..where((row) => row.spaceId.equals(spaceId))).go();
          await (_database.delete(
            _database.settleTransfersTable,
          )..where((row) => row.spaceId.equals(spaceId))).go();
          await _database.batch(
            (batch) => batch
              ..insertAll(_database.sharedExpensesTable, [
                for (final dto in expenses)
                  SharedExpensesTableCompanion.insert(
                    transactionId: dto.transactionId,
                    spaceId: dto.spaceId,
                    amountCents: dto.amountCents,
                    currency: dto.currency,
                    payerId: dto.payerId,
                    balanced: dto.balanced,
                  ),
              ])
              ..insertAll(_database.expenseSharesTable, [
                for (final dto in expenses)
                  for (final share in dto.shares)
                    ExpenseSharesTableCompanion.insert(
                      transactionId: dto.transactionId,
                      userId: share.userId,
                      amountCents: share.amountCents,
                    ),
              ])
              ..insertAll(_database.settlementsTable, [
                for (final dto in settlements)
                  SettlementsTableCompanion.insert(
                    id: dto.id,
                    spaceId: dto.spaceId,
                    fromUser: dto.fromUser,
                    toUser: dto.toUser,
                    amountCents: dto.amountCents,
                    currency: dto.currency,
                    transactionId: Value(dto.transactionId),
                    createdAt: dto.createdAt,
                  ),
              ])
              ..insertAll(_database.memberBalancesTable, [
                for (final dto in balances)
                  MemberBalancesTableCompanion.insert(
                    spaceId: spaceId,
                    currency: dto.currency,
                    userId: dto.userId,
                    netCents: dto.netCents,
                  ),
              ])
              ..insertAll(_database.settleTransfersTable, [
                for (final dto in plan)
                  SettleTransfersTableCompanion.insert(
                    spaceId: spaceId,
                    currency: dto.currency,
                    fromUser: dto.fromUser,
                    toUser: dto.toUser,
                    amountCents: dto.amountCents,
                    paidOn: Value(
                      paidOn[(dto.currency, dto.fromUser, dto.toUser)],
                    ),
                  ),
              ]),
          );
        });
      });

  static List<Map<String, Object?>>? _shares(List<ExpenseShare>? shares) =>
      shares == null
      ? null
      : [
          for (final share in shares)
            {'user_id': share.userId, 'amount_cents': share.amount.cents},
        ];

  @override
  Future<Result<void, Failure>> share({
    required String transactionId,
    required String spaceId,
    Money? amount,
    List<ExpenseShare>? shares,
  }) => guardRemote(
    () => _remote.call<void>('share_expense', {
      'p_transaction_id': transactionId,
      'p_space_id': spaceId,
      'p_amount_cents': amount?.cents,
      'p_shares': _shares(shares),
    }),
  );

  @override
  Future<Result<void, Failure>> setShares(
    String transactionId,
    List<ExpenseShare>? shares,
  ) => guardRemote(
    () => _remote.call<void>('set_shared_expense_shares', {
      'p_transaction_id': transactionId,
      'p_shares': _shares(shares),
    }),
  );

  @override
  Future<Result<void, Failure>> setCategory(
    String transactionId,
    String categoryId,
  ) => guardRemote(
    () => _remote.call<void>('set_shared_expense_category', {
      'p_transaction_id': transactionId,
      'p_category_id': categoryId,
    }),
  );

  @override
  Future<Result<void, Failure>> unshare(String transactionId) => guardRemote(
    () => _remote.call<void>('unshare_expense', {
      'p_transaction_id': transactionId,
    }),
  );

  @override
  Future<Result<void, Failure>> recordSettlement(SettleTransfer transfer) =>
      guardRemote(
        () => _remote.call<void>('record_settlement', {
          'p_space_id': transfer.spaceId,
          'p_from': transfer.fromUser,
          'p_to': transfer.toUser,
          'p_amount_cents': transfer.amount.cents,
          'p_currency': transfer.amount.currency.code,
        }),
      );

  @override
  Future<Result<void, Failure>> deleteSettlement(String settlementId) =>
      guardRemote(
        () => _remote.call<void>('delete_settlement', {
          'p_settlement_id': settlementId,
        }),
      );
}
