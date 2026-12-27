import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// An account that a file may be of, and how many operations of the file it
/// already has.
typedef AccountMatch = ({Account account, int known});

/// The accounts a file may be of, the most likely first, or why it brings
/// nothing to any of them.
typedef FileMatch = ({List<AccountMatch> accounts, FileProblem? problem});

/// Guesses which account a file is of.
@immutable
final class MatchAccounts {
  /// Creates the use case.
  const new({required this.today});

  /// How many days apart a file and an account may date the same operation:
  /// as many as the server allows.
  static const _daysApart = 4;

  /// The current day.
  final DateTime today;

  ReadStatement _readerIn(Currency currency, {String accountName = ''}) =>
      ReadStatement(currency: currency, today: today, accountName: accountName);

  /// Compares the file [bytes] with the [transactions] of [accounts]. The one
  /// that already has the most of its operations comes first; when none has
  /// any, those that no bank fills do. The accounts that cannot hold any, for
  /// being in another currency, are left out.
  FileMatch call(
    Uint8List bytes, {
    required List<Account> accounts,
    required List<AccountTransaction> transactions,
  }) {
    final currencies = {
      for (final account in accounts) account.balance.currency,
    };
    final readings = {
      for (final currency in currencies.isEmpty ? {Currency.eur} : currencies)
        currency: _readerIn(currency)(bytes),
    };
    final matches = [
      for (final account in accounts)
        if (readings[account.balance.currency] case StatementRead(
          :final statement,
        ))
          (account: account, known: _knownTo(account, statement, transactions)),
    ];
    int rankOf(AccountMatch match) => match.known > 0
        ? match.known
        : match.account.isManual
        ? 0
        : -1;
    return (
      accounts: matches..sort((a, b) => rankOf(b).compareTo(rankOf(a))),
      problem: switch (readings.values.first) {
        StatementUnreadable(:final problem)
            when readings.values.every((it) => it is StatementUnreadable) =>
          problem,
        _ => null,
      },
    );
  }

  /// How many operations of [file] are among those of [account].
  int _knownTo(
    Account account,
    Statement file,
    List<AccountTransaction> transactions,
  ) {
    // A file of several accounts may name this one.
    final Statement(:lines) = file.accounts.isEmpty
        ? file
        : _readerIn(
            account.balance.currency,
            accountName: account.name,
          ).read(file.table, file.layout);
    final written = _daysByAmount([
      for (final line in lines) (line.amount, line.bookedAt),
    ]);
    final booked = _daysByAmount([
      for (final transaction in transactions)
        if (transaction.accountId == account.id)
          (transaction.amount, transaction.bookedAt),
    ]);
    var known = 0;
    for (final MapEntry(key: amount, value: days) in written.entries) {
      known += _pairs(days, booked[amount] ?? const []);
    }
    return known;
  }

  /// The days of [operations], in order, by amount.
  static Map<Money, List<DateTime>> _daysByAmount(
    List<(Money, DateTime)> operations,
  ) {
    final days = <Money, List<DateTime>>{};
    for (final (amount, day) in operations) {
      (days[amount] ??= []).add(DateTime.utc(day.year, day.month, day.day));
    }
    for (final sameAmount in days.values) {
      sameAmount.sort();
    }
    return days;
  }

  /// How many days of [a] have one of [b] near enough, each used once.
  static int _pairs(List<DateTime> a, List<DateTime> b) {
    var (i, j, pairs) = (0, 0, 0);
    while (i < a.length && j < b.length) {
      final apart = a[i].difference(b[j]).inDays;
      if (apart.abs() <= _daysApart) pairs++;
      if (apart <= _daysApart) i++;
      if (apart >= -_daysApart) j++;
    }
    return pairs;
  }
}
