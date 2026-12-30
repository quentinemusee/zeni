import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// The balance header of a space in one currency, computed by the server
/// (`public.balance_header`).
@immutable
final class BalanceHeader {
  /// Creates a header.
  const new({
    required this.balance,
    required this.reserved,
    required this.plannedOut,
    required this.plannedIn,
    required this.available,
    required this.monthEnd,
  });

  /// The current accounts (expected balance when the bank gives one).
  final Money balance;

  /// Set aside by the provisions and not spent yet.
  final Money reserved;

  /// The recurring debits still expected this budget month.
  final Money plannedOut;

  /// The recurring credits still expected this budget month.
  final Money plannedIn;

  /// What can be spent: balance − reserved − planned debits.
  final Money available;

  /// The expected balance at the end of the budget month.
  final Money monthEnd;
}

/// The header to show among [headers]: the one in [currency], the main one
/// of the space, or the first there is when it has nothing in it; `null`
/// until they are synced.
BalanceHeader? mainHeader(Iterable<BalanceHeader> headers, Currency currency) =>
    headers
        .where((header) => header.balance.currency == currency)
        .firstOrNull ??
    headers.firstOrNull;
