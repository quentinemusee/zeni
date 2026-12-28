import 'dart:math';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/file_text.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';
import 'package:zeni/features/files/domain/entities/written_values.dart';
import 'package:zeni/features/files/domain/usecases/find_layout.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// Why a file gives no operation.
enum FileProblem {
  /// It is not a CSV file: a PDF, a spreadsheet, a picture.
  notCsv,

  /// It holds none.
  noOperation,

  /// It holds more than what can be imported at once.
  tooLong,

  /// The phone does not give it.
  unreadable,
}

/// What came out of a file: a statement or a problem.
@immutable
sealed class StatementReading {
  const new();
}

/// The file could be read.
final class StatementRead extends StatementReading {
  /// Creates the outcome.
  const new(this.statement);

  /// What it says.
  final Statement statement;
}

/// The file gives no operation.
final class StatementUnreadable extends StatementReading {
  /// Creates the outcome.
  const new(this.problem);

  /// Why.
  final FileProblem problem;
}

/// Reads the operations in the file that a bank gives.
@immutable
final class ReadStatement {
  /// Creates the reader of the files of an account in [currency], named
  /// [accountName].
  const new({
    required this.currency,
    required this.today,
    required this.accountName,
  });

  /// The currency of the account.
  final Currency currency;

  /// The current day.
  final DateTime today;

  /// The name of the account, for the files that hold several.
  final String accountName;

  /// The most operations of an import.
  static const maxLines = 10000;

  /// The most rows of a file, that may hold several accounts.
  static const int _mostRows = 5 * maxLines;

  /// The start of the text files that are something else: a web page, a PDF,
  /// or what accounting programs exchange.
  static final _otherFormats = RegExp(
    '^(?:%PDF|<|OFXHEADER|!Type)',
    caseSensitive: false,
  );

  /// The first day that the server takes, as a [calendarDay].
  static const _firstDay = 19700101;

  /// How many days ahead an operation may be: the server takes a week, by its
  /// own clock, which may be a day behind the one of the phone.
  static const _daysAhead = 6;

  /// The last day that the server takes, as a [calendarDay].
  int get _lastDay {
    final DateTime(:year, :month, :day) = DateTime(
      today.year,
      today.month,
      today.day + _daysAhead,
    );
    return (year * 100 + month) * 100 + day;
  }

  /// Enough of a file to tell what separates its cells.
  static const _sample = 50000;

  /// Reads the [bytes] of a file.
  StatementReading call(Uint8List bytes) {
    final text = decodeText(bytes);
    if (text == null || _otherFormats.hasMatch(text.trimLeft())) {
      return const StatementUnreadable(FileProblem.notCsv);
    }
    final rows = readCells(text, _separatorOf(text), mostRows: _mostRows + 1);
    if (rows.length > _mostRows) {
      return const StatementUnreadable(FileProblem.tooLong);
    }
    final found = findLayout(rows, today: today, currency: currency.code);
    if (found == null) {
      return const StatementUnreadable(FileProblem.noOperation);
    }
    final (table, layout) = found;
    final statement = read(table, layout);
    return switch (statement.lines.length) {
      0 when layout.isComplete => const StatementUnreadable(
        FileProblem.noOperation,
      ),
      > maxLines => const StatementUnreadable(FileProblem.tooLong),
      _ => StatementRead(statement),
    };
  }

  static String _separatorOf(String text) {
    final sample = text.length > _sample ? text.substring(0, _sample) : text;
    int scoreOf(String separator) => readCells(sample, separator)
        .where((row) => row.length > 1)
        .where((row) => row.any((cell) => readDay(cell) != null))
        .fold(0, (sum, row) => sum + (row.any(isPreciseAmount) ? 2 : 1));
    return const [
      ';',
      '\t',
      ',',
      '|',
    ].reduce((a, b) => scoreOf(b) > scoreOf(a) ? b : a);
  }

  /// Reads the operations of [table] with [layout], those of [account] when
  /// it holds several.
  Statement read(
    StatementTable table,
    StatementLayout layout, {
    String? account,
  }) {
    final accounts = _accountsOf(table, layout);
    final shown = accounts.length > 1 || table.accounts.isNotEmpty
        ? account ?? accounts.firstOrNull
        : null;
    final lines = <StatementLine>[];
    final skipped = <SkippedRow>[];
    final unnamed = <int>[];
    // The rows that cannot be operations: they may tell the balance.
    final others = <int>{};
    final dates = <int, DateTime>{};
    var isLine = false;
    for (var row = table.start; row < table.rows.length; row++) {
      final cells = table.rows[row];
      if (row > table.start && _goesOn(cells, table.rows[row - 1], layout)) {
        if (isLine) {
          lines.last = lines.last.saying(cellOf(cells, layout.label));
        }
        continue;
      }
      isLine = false;
      if (shown != null && _accountAt(row, table, layout) != shown) continue;
      final (:line, :reason) = _lineOf(table, row, layout, dates);
      isLine = line != null;
      if (line != null) {
        final part = readPart(cellOf(cells, layout.part)) ?? 1;
        if (part > 1 && lines.isNotEmpty && lines.last.isLike(line)) {
          lines.last = lines.last.plus(line.amount);
        } else {
          lines.add(line);
        }
      }
      if (reason != null) skipped.add((text: _textOf(cells), reason: reason));
      if (reason == SkipReason.noLabel) unnamed.add(row);
      if (reason == SkipReason.noDay || reason == SkipReason.balance) {
        others.add(row);
      }
    }
    return Statement(
      table: table,
      layout: layout,
      lines: lines,
      skipped: skipped,
      accounts: accounts,
      account: shown,
      balance: lines.isEmpty
          ? null
          : _runningBalance(table, layout, lines) ??
                (layout.part == null &&
                        (shown == null || table.accounts.isNotEmpty)
                    ? _writtenBalance(
                        table,
                        layout,
                        lines,
                        others,
                        unnamed,
                        shown,
                      )
                    : null),
    );
  }

  /// The account of a [row], by the column that names it or by the title
  /// above.
  static String? _accountAt(
    int row,
    StatementTable table,
    StatementLayout layout,
  ) => layout.account == null
      ? table.accounts
            .where((account) => account.start <= row && row < account.end)
            .firstOrNull
            ?.name
      : cellOf(table.rows[row], layout.account);

  /// Whether a row of [cells] only goes on with the label of the one [above]:
  /// some banks write the details of an operation below it.
  static bool _goesOn(
    List<String> cells,
    List<String> above,
    StatementLayout layout,
  ) {
    final label = layout.label ?? 0;
    return label > 0 &&
        cells.length == above.length &&
        cellOf(cells, label).isNotEmpty &&
        cells.indexed.every((cell) => cell.$1 == label || cell.$2.isEmpty);
  }

  /// Whether the days of [statement] make sense both ways, with the month
  /// after the day or before it.
  static bool hasDoubtfulDays(Statement statement) {
    final Statement(:table, :layout) = statement;
    final days = [
      for (final row in table.rows.skip(table.start))
        ?readDay(cellOf(row, layout.day)),
    ];
    return days.any((day) => day.first != day.second) &&
        days.every(
          (day) =>
              !day.isYearFirst &&
              calendarDay(day) != null &&
              calendarDay(day, isMonthFirst: true) != null,
        );
  }

  /// The accounts of the file: the one that has the name of the account
  /// first, then those with the most operations.
  List<String> _accountsOf(StatementTable table, StatementLayout layout) {
    final counts = <String, int>{};
    for (var row = table.start; row < table.rows.length; row++) {
      if (readDay(cellOf(table.rows[row], layout.day)) == null) continue;
      final account = _accountAt(row, table, layout) ?? '';
      if (account.isEmpty) continue;
      counts.update(account, (count) => count + 1, ifAbsent: () => 1);
    }
    final name = foldText(accountName);
    int rankOf(String account) =>
        foldText(account).contains(name) ? table.rows.length : counts[account]!;
    return counts.keys.toList()..sort((a, b) => rankOf(b).compareTo(rankOf(a)));
  }

  ({StatementLine? line, SkipReason? reason}) _lineOf(
    StatementTable table,
    int row,
    StatementLayout layout,
    Map<int, DateTime> dates,
  ) {
    final cells = table.rows[row];
    if (_notBooked.hasMatch(foldText(cellOf(cells, layout.state)))) {
      return (line: null, reason: SkipReason.notBooked);
    }
    final written = readDay(cellOf(cells, layout.day));
    final day = written == null
        ? null
        : calendarDay(written, isMonthFirst: layout.isMonthFirst);
    if (day == null) return (line: null, reason: SkipReason.noDay);
    if (table.width case final width?
        when cells.skip(width).any((cell) => cell.isNotEmpty)) {
      return (line: null, reason: SkipReason.shifted);
    }
    final other = cellOf(cells, layout.currency).toUpperCase();
    if (other.length == 3 && other != currency.code) {
      return (line: null, reason: SkipReason.otherCurrency);
    }
    final cents = _centsOf(cells, layout);
    if (cents == 0) return (line: null, reason: SkipReason.noAmount);
    final counterparty = layout.counterparties
        .map((column) => cellOf(cells, column))
        .where(_word.hasMatch)
        .firstOrNull;
    final label = [
      fromTextCell(cellOf(cells, layout.label)),
      counterparty ?? '',
      cellOf(cells, layout.type),
    ].where(_word.hasMatch).firstOrNull;
    if (label == null) return (line: null, reason: SkipReason.noLabel);
    if (_balanceLabel.hasMatch(foldText(label))) {
      return (line: null, reason: SkipReason.balance);
    }
    // The server refuses the whole file for one such day.
    if (day < _firstDay || day > _lastDay) {
      return (line: null, reason: SkipReason.farDay);
    }
    return (
      line: StatementLine(
        number: row,
        bookedAt: dates[day] ??= dateOf(day),
        amount: Money(cents, currency),
        label: label,
        counterparty: counterparty,
      ),
      reason: null,
    );
  }

  static final _notBooked = RegExp(
    'pending|attente|venir|reverted|declined|failed|cancel|annul|refus|rejet',
  );
  static final _word = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// The labels that only tell a balance or a total. Not all those that name
  /// one: a `SOLDE DE TOUT COMPTE` is paid, and so is `TOTAL ENERGIES`.
  static final _balanceLabel = RegExp(
    r'^(?:ancien|nouveau) solde|^solde(?:$| (?:initial|final|precedent'
    r'|crediteur|debiteur|au \d))|^(?:opening|closing) balance'
    '|^balance (?:brought|carried) forward|^(?:anfangs|end)saldo'
    '|^total (?:des? |of )?(?:mouvement|operation|debit|credit|transaction)',
  );

  /// The amount of a row, with what the bank takes on top of it; zero when it
  /// has none.
  int _centsOf(List<String> cells, StatementLayout layout) {
    int at(int? column) =>
        readAmount(cellOf(cells, column), decimals: currency.decimalDigits) ??
        0;
    final int cents;
    if (layout.hasTwoAmounts) {
      cents = at(layout.moneyIn).abs() - at(layout.moneyOut).abs();
    } else {
      final amount = at(layout.moneyOut);
      cents = switch (goesOutBySign[foldText(
        cellOf(cells, layout.direction),
      )]) {
        true => -amount.abs(),
        false => amount.abs(),
        null => amount,
      };
    }
    return (layout.isReversed ? -cents : cents) - at(layout.fee).abs();
  }

  static String _textOf(List<String> cells) =>
      cells.where((cell) => cell.isNotEmpty).join(' · ');

  /// The balance after the last operation, from the column that gives it for
  /// each of them, or for some.
  StatedBalance? _runningBalance(
    StatementTable table,
    StatementLayout layout,
    List<StatementLine> lines,
  ) {
    if (layout.balance == null) return null;
    int? levelOf(int line) => readAmount(
      cellOf(table.rows[lines[line].number], layout.balance),
      decimals: currency.decimalDigits,
    );
    // Either the balance moves with each operation, or it is the one of the
    // day of the file. A line without a balance proves nothing.
    bool isAfter(int line, int previous) {
      final (level, before) = (levelOf(line), levelOf(previous));
      return level == null ||
          before == null ||
          level == before ||
          level - before == lines[line].amount.cents;
    }

    final end = lines.length - 1;
    // The balance when the [newest] line is at one end, and the others come
    // [step] by step.
    StatedBalance? from(int newest, int step) {
      var after = 0;
      for (var line = newest; line >= 0 && line <= end; line += step) {
        if (levelOf(line) case final level?) {
          return (
            amount: Money(level + after, currency),
            date: _lastDayOf(lines),
          );
        }
        after += lines[line].amount.cents;
      }
      return null;
    }

    final byDay = lines.first.bookedAt.compareTo(lines.last.bookedAt);
    if (byDay != 0) {
      final (newest, step) = byDay > 0 ? (0, 1) : (end, -1);
      return isAfter(newest, newest + step) ? from(newest, step) : null;
    }
    // The days do not tell which line is the last: the balances do, when
    // every line follows the one before it in one order only, or when both
    // orders end with the same balance.
    final found = {
      for (final (newest, step) in [(0, 1), (end, -1)])
        if ([
          for (var line = newest; line != end - newest; line += step)
            isAfter(line, line + step),
        ].every((follows) => follows))
          from(newest, step),
    };
    return found.length == 1 ? found.single : null;
  }

  static final _balanceWord = RegExp('solde|balance');
  static final _otherBalance = RegExp(
    'franc|initial|ancien|precedent|debut|opening|brought',
  );
  static final _dayInText = RegExp(r'\d{1,4}[/.\-]\d{1,2}[/.\-]\d{2,4}');
  // Each number is tried once: a long one would take minutes.
  static final _amountInText = RegExp(
    r"[-+−]?(?<!\d)\d{1,3}(?:[ .,']?\d{3}){0,4}[.,]\d\d(?!\d)",
  );

  /// The balance written above or below the operations, `Solde au 12/03/2026
  /// 1 234,56 €`, or in a row that sums the file up; for one [account] when
  /// the file gives several one after the other. Only the rows above the
  /// operations, the [others] that cannot be one and the last of the file when
  /// it is the only one [unnamed] may tell it: an operation left out, or what
  /// goes on below one, may hold the word and an amount.
  StatedBalance? _writtenBalance(
    StatementTable table,
    StatementLayout layout,
    List<StatementLine> lines,
    Set<int> others,
    List<int> unnamed,
    String? account,
  ) {
    final last = _lastDayOf(lines);
    // The day of the file, `Date;12/03/2026`, or the end of its period.
    final titled = [
      for (final row in table.rows.take(table.start).map(_textOf))
        if (foldText(row).startsWith('date')) ?_lastDayIn(row),
    ].fold(last, (a, b) => a.isBefore(b) ? b : a);
    // Some banks end with the day and the balance, without a word.
    final closing =
        unnamed.length == 1 && unnamed.single == table.rows.length - 1;
    StatedBalance? found;
    for (final (index, row) in table.rows.indexed) {
      final isClosing = closing && index == unnamed.single;
      if (index >= table.start && !others.contains(index) && !isClosing) {
        continue;
      }
      if (account != null && _accountAt(index, table, layout) != account) {
        continue;
      }
      final text = _textOf(row);
      final folded = foldText(text);
      final tells =
          _balanceWord.hasMatch(folded) && !_otherBalance.hasMatch(folded) ||
          index < table.start && _sumsUp(row) ||
          isClosing;
      if (!tells) continue;
      final amounts = _amountInText.allMatches(
        text.replaceAll(_dayInText, '·'),
      );
      if (amounts.isEmpty) continue;
      final written = readAmount(
        amounts.last[0]!,
        decimals: currency.decimalDigits,
      );
      final on = _lastDayIn(text) ?? titled;
      if (written == null || on.isBefore(last)) continue;
      final cents = folded.contains('debiteur') ? -written.abs() : written;
      if (found == null || on.isAfter(found.date)) {
        found = (amount: Money(cents, currency), date: on);
      }
    }
    return found;
  }

  /// Whether [row], above the operations, holds the account, a day and, at
  /// its end, an amount.
  static bool _sumsUp(List<String> row) {
    final cells = [
      for (final cell in row)
        if (cell.isNotEmpty) cell,
    ];
    return cells.length > 2 &&
        isPreciseAmount(cells.last) &&
        cells.any((cell) => readDay(cell) != null);
  }

  /// The latest of the days written in [text].
  static DateTime? _lastDayIn(String text) {
    final days = [
      for (final match in _dayInText.allMatches(text))
        if (readDay(match[0]!) case final written?) ?calendarDay(written),
    ];
    return days.isEmpty ? null : dateOf(days.reduce(max));
  }

  static DateTime _lastDayOf(List<StatementLine> lines) => lines
      .map((line) => line.bookedAt)
      .reduce((a, b) => a.isBefore(b) ? b : a);
}
