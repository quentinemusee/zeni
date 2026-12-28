import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/budgets/data/budgets_remote_data_source.dart';
import 'package:zeni/features/files/data/imports_dtos.dart';
import 'package:zeni/features/files/data/imports_remote_data_source.dart';
import 'package:zeni/features/files/domain/entities/account_import.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/repositories/imports_repository.dart';

typedef _Json = Map<String, Object?>;

/// [ImportsRepository] backed by the drift cache and Supabase.
class DriftImportsRepository implements ImportsRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final ImportsRemoteDataSource _remote;

  static const Map<LineChoice, String> _choices = {
    LineChoice.addIfNew: 'new',
    LineChoice.add: 'add',
    LineChoice.leaveOut: 'skip',
  };

  @override
  Stream<Map<String, AccountImport>?> watchLastImports() => _database
      .select(_database.importsTable)
      .watchSingleOrNull()
      .map((row) => row == null ? null : _lastOf(row.content));

  static Map<String, AccountImport> _lastOf(String content) {
    final last = <String, AccountImport>{};
    // The server gives the last one first.
    for (final json in (jsonDecode(content) as List).cast<_Json>()) {
      final dto = AccountImportDto.fromJson(json);
      last[dto.accountId] ??= AccountImport(
        id: dto.id,
        accountId: dto.accountId,
        importedAt: dto.createdAt.toLocal(),
        addedCount: dto.addedCount,
      );
    }
    return last;
  }

  @override
  Future<Result<void, Failure>> refresh() => guardRemote(() async {
    final imports = await _remote.fetch();
    if (imports == null) return;
    await _database
        .into(_database.importsTable)
        .insertOnConflictUpdate(
          ImportsTableCompanion.insert(
            id: const Value(0),
            content: jsonEncode(imports),
          ),
        );
  });

  @override
  Future<Result<ImportPreview, Failure>> preview(
    String accountId,
    List<StatementLine> lines,
  ) => guardRemote(() async {
    final dto = await _remote.preview(accountId, [
      for (final line in lines) _json(line),
    ]);
    return ImportPreview(
      known: {for (final known in dto.known) known.line},
      balance: Money(dto.balanceCents, lines.first.amount.currency),
      countedUntil: dto.countedUntil,
    );
  });

  @override
  Future<Result<int, Failure>> importLines(
    String importId,
    String accountId,
    ImportDraft draft,
  ) => guardRemote(
    () => _remote.importLines(
      importId,
      accountId,
      [
        for (final line in draft.statement.lines)
          {..._json(line), 'choice': _choices[draft.choiceOf(line)]},
      ],
      balanceCents: draft.balanceSource == BalanceSource.computed
          ? null
          : draft.balance.cents,
    ),
  );

  @override
  Future<Result<void, Failure>> undo(String importId) =>
      guardRemote(() => _remote.undo(importId));

  static _Json _json(StatementLine line) => {
    'line': line.number,
    'booked_at': BudgetsRemoteDataSource.formatDate(line.bookedAt),
    'amount_cents': line.amount.cents,
    'raw_label': line.label,
    'counterparty': ?line.counterparty,
  };
}
