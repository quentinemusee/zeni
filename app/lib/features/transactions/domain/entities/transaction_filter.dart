import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_period.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_query.dart';

/// Which transactions of a list to show.
enum TransactionChoice {
  /// Every transaction.
  all,

  /// The ones without a category yet.
  toSort,

  /// Money going out, transfers between accounts left out.
  spending,

  /// Money coming in, transfers between accounts left out.
  income,
}

/// What the list of every transaction shows.
@immutable
final class TransactionFilter {
  /// Creates a filter; the default shows the current budget month.
  const new({
    this.text = '',
    this.accountIds = const {},
    this.choice = TransactionChoice.all,
    this.span = PeriodSpan.month,
    this.offset = 0,
  });

  /// The search, as typed (see [TransactionQuery]).
  final String text;

  /// Only these accounts; every account when empty.
  final Set<String> accountIds;

  /// Only the transactions of this choice.
  final TransactionChoice choice;

  /// The length of the period shown; `null` for every date.
  final PeriodSpan? span;

  /// How many periods before (negative) or after the current one it is.
  final int offset;

  /// Whether something is searched.
  bool get isSearching => text.trim().isNotEmpty;

  /// Whether what is looked for may be of any date: a search. What is left
  /// to sort stays that of the period shown: the old ones are no worry of
  /// today.
  bool get looksEverywhere => isSearching;

  /// Whether [transaction] passes the choices of accounts, [query] (the
  /// search, read) and [choice]; the period is up to the caller.
  /// [searchable] gives the texts the search looks into, folded.
  bool matches(
    AccountTransaction transaction, {
    required TransactionQuery query,
    required bool Function(AccountTransaction transaction) isToSort,
    required String Function(AccountTransaction transaction) searchable,
  }) {
    if (accountIds.isNotEmpty && !accountIds.contains(transaction.accountId)) {
      return false;
    }
    final chosen = switch (choice) {
      TransactionChoice.all => true,
      TransactionChoice.toSort => isToSort(transaction),
      TransactionChoice.spending =>
        transaction.amount.isNegative && !transaction.isTransfer,
      TransactionChoice.income =>
        !transaction.amount.isNegative && !transaction.isTransfer,
    };
    return chosen &&
        (query.isEmpty || query.matches(transaction, searchable(transaction)));
  }

  /// A copy with the given fields replaced; [span] is always replaced.
  TransactionFilter copyWith({
    required PeriodSpan? span,
    String? text,
    Set<String>? accountIds,
    TransactionChoice? choice,
    int? offset,
  }) => TransactionFilter(
    text: text ?? this.text,
    accountIds: accountIds ?? this.accountIds,
    choice: choice ?? this.choice,
    span: span,
    offset: offset ?? this.offset,
  );
}
