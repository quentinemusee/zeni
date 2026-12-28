import 'package:meta/meta.dart';

/// An import that was done, and can be undone as long as it is the last of
/// its account.
@immutable
final class AccountImport {
  /// Creates an import.
  const new({
    required this.id,
    required this.accountId,
    required this.importedAt,
    required this.addedCount,
  });

  /// Its id.
  final String id;

  /// The account it went to.
  final String accountId;

  /// When it was done.
  final DateTime importedAt;

  /// How many operations it added.
  final int addedCount;
}
