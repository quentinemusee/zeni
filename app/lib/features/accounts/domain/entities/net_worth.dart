import 'package:meta/meta.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';

/// The total of the visible accounts of one kind, computed by the server.
@immutable
final class NetWorthLine {
  /// Creates a line.
  const new({
    required this.kind,
    required this.balance,
    required this.accountCount,
    this.expectedBalance,
  });

  /// The account kind.
  final AccountKind kind;

  /// The sum of the balances.
  final Money balance;

  /// The sum of the expected balances, the booked one standing in for
  /// accounts without any; `null` when none of them has one.
  final Money? expectedBalance;

  /// How many accounts are summed.
  final int accountCount;

  @override
  bool operator ==(Object other) =>
      other is NetWorthLine &&
      other.kind == kind &&
      other.balance == balance &&
      other.accountCount == accountCount &&
      other.expectedBalance == expectedBalance;

  @override
  int get hashCode => Object.hash(kind, balance, accountCount, expectedBalance);

  @override
  String toString() => 'NetWorthLine($kind, $balance, $accountCount)';
}

/// The net worth in one currency, converted by the server at the reference
/// rates of the European Central Bank.
@immutable
final class ConvertedNetWorth {
  /// Creates a converted net worth.
  const new({
    required this.total,
    required this.ratesOn,
    this.leftOut = const [],
  });

  /// The total, in the main currency of the space.
  final Money total;

  /// The day the rates were published.
  final DateTime ratesOn;

  /// The currencies without a rate, which [total] does not count.
  final List<Currency> leftOut;
}

/// The net worth: the server's per-kind totals of the visible accounts.
@immutable
final class NetWorth {
  /// Creates a net worth from the server [lines].
  const new(this.lines, {this.converted});

  /// One line per kind and currency.
  final List<NetWorthLine> lines;

  /// Its total in one currency; `null` when there is nothing to convert, or
  /// no rate to do it.
  final ConvertedNetWorth? converted;

  /// Whether no account is counted.
  bool get isEmpty => lines.isEmpty;

  /// The currencies it holds, [main] first when it is one of them, then by
  /// code: they are never added together.
  List<Currency> currencies(Currency main) =>
      mainFirst(lines.map((line) => line.balance.currency), main);

  /// The line of [kind] in [currency], or `null` when there is none.
  NetWorthLine? line(AccountKind kind, Currency currency) => lines
      .where((line) => line.kind == kind && line.balance.currency == currency)
      .firstOrNull;

  /// The total in [currency] over every kind.
  Money total(Currency currency) =>
      _linesIn(currency)
          .fold(Money.zero(currency), (sum, line) => sum + line.balance);

  /// The expected total in [currency], the booked balance standing in for
  /// lines without an expected one; `null` when no line has one.
  Money? expectedTotal(Currency currency) {
    final lines = _linesIn(currency).toList();
    if (lines.every((line) => line.expectedBalance == null)) return null;
    return lines.fold<Money>(
      Money.zero(currency),
      (sum, line) => sum + (line.expectedBalance ?? line.balance),
    );
  }

  Iterable<NetWorthLine> _linesIn(Currency currency) =>
      lines.where((line) => line.balance.currency == currency);
}
