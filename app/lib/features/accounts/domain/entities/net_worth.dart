import 'package:meta/meta.dart';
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
  });

  /// The account kind.
  final AccountKind kind;

  /// The sum of the balances.
  final Money balance;

  /// How many accounts are summed.
  final int accountCount;

  @override
  bool operator ==(Object other) =>
      other is NetWorthLine &&
      other.kind == kind &&
      other.balance == balance &&
      other.accountCount == accountCount;

  @override
  int get hashCode => Object.hash(kind, balance, accountCount);

  @override
  String toString() => 'NetWorthLine($kind, $balance, $accountCount)';
}

/// The net worth: the server's per-kind totals of the visible accounts.
@immutable
final class NetWorth {
  /// Creates a net worth from the server [lines].
  const new(this.lines);

  /// One line per kind and currency.
  final List<NetWorthLine> lines;

  /// Whether no account is counted.
  bool get isEmpty => lines.isEmpty;

  /// The line of [kind] in euros, or `null` when there is none.
  NetWorthLine? line(AccountKind kind) => lines
      .where(
        (line) => line.kind == kind && line.balance.currency == Currency.eur,
      )
      .firstOrNull;

  /// The euro total over every kind (V1 is single-currency).
  Money get total => lines
      .where((line) => line.balance.currency == Currency.eur)
      .fold(const Money.zero(Currency.eur), (sum, line) => sum + line.balance);
}
