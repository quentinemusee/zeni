import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/files/domain/entities/account_import.dart';
import 'package:zeni/features/files/domain/entities/import_draft.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';

/// The operations that files bring to the accounts.
abstract interface class ImportsRepository {
  /// The last import of each account that has one, by account; `null` while
  /// the server does not know about imports.
  Stream<Map<String, AccountImport>?> watchLastImports();

  /// Fetches the imports into the cache.
  Future<Result<void, Failure>> refresh();

  /// Asks what importing [lines] into an account would do; changes nothing.
  Future<Result<ImportPreview, Failure>> preview(
    String accountId,
    List<StatementLine> lines,
  );

  /// Does the import of [draft]; returns how many operations it added. Asked
  /// twice with the same [importId], it is done once.
  Future<Result<int, Failure>> importLines(
    String importId,
    String accountId,
    ImportDraft draft,
  );

  /// Takes back the last import of an account, and the balance it had.
  Future<Result<void, Failure>> undo(String importId);
}
