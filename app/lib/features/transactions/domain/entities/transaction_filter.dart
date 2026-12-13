import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';

/// What the transaction list shows.
@immutable
final class TransactionFilter {
  /// Creates a filter; the default shows everything.
  const new({
    this.query = '',
    this.accountIds = const {},
    this.period,
    this.uncategorizedId,
  });

  /// Text the label or the other party must contain (case and accents
  /// ignored).
  final String query;

  /// Only these accounts; every account when empty.
  final Set<String> accountIds;

  /// Only the transactions booked in this period; every date when null.
  final TransactionPeriod? period;

  /// Only the transactions of this (uncategorized) category, when set.
  final String? uncategorizedId;

  /// Whether [transaction] passes the filter.
  bool matches(AccountTransaction transaction) {
    if (accountIds.isNotEmpty && !accountIds.contains(transaction.accountId)) {
      return false;
    }
    if (period case final period?
        when !period.containsDay(transaction.bookedAt)) {
      return false;
    }
    if (uncategorizedId != null && transaction.categoryId != uncategorizedId) {
      return false;
    }
    final needle = fold(query.trim());
    if (needle.isEmpty) return true;
    return fold(transaction.rawLabel).contains(needle) ||
        fold(transaction.counterparty ?? '').contains(needle);
  }

  /// A copy with the given fields replaced; [period] is always replaced.
  TransactionFilter copyWith({
    required TransactionPeriod? period,
    String? query,
    Set<String>? accountIds,
  }) => TransactionFilter(
    query: query ?? this.query,
    accountIds: accountIds ?? this.accountIds,
    period: period,
    uncategorizedId: uncategorizedId,
  );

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
