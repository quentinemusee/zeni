import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// What the transaction list shows.
@immutable
final class TransactionFilter {
  /// Creates a filter; the default shows everything.
  const new({this.query = '', this.accountId, this.uncategorizedId});

  /// Text the label or the other party must contain (case and accents
  /// ignored).
  final String query;

  /// Only this account, when set.
  final String? accountId;

  /// Only the transactions of this (uncategorized) category, when set.
  final String? uncategorizedId;

  /// Whether [transaction] passes the filter.
  bool matches(AccountTransaction transaction) {
    if (accountId != null && transaction.accountId != accountId) return false;
    if (uncategorizedId != null && transaction.categoryId != uncategorizedId) {
      return false;
    }
    final needle = fold(query.trim());
    if (needle.isEmpty) return true;
    return fold(transaction.rawLabel).contains(needle) ||
        fold(transaction.counterparty ?? '').contains(needle);
  }

  /// Lower case without accents.
  static String fold(String text) {
    const from = 'àâäáãåçéèêëíìîïñóòôöõúùûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    final buffer = StringBuffer();
    for (final char in text.toLowerCase().split('')) {
      final index = from.indexOf(char);
      buffer.write(index == -1 ? char : to[index]);
    }
    return buffer.toString();
  }
}
