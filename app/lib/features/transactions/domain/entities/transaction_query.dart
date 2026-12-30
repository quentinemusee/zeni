import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// A part of a search the app understood, with the text it was typed as.
@immutable
sealed class QueryPart {
  const new(this.start, this.end);

  /// Where the part starts in the search.
  final int start;

  /// Where it ends.
  final int end;
}

/// An amount, whatever its direction: `> 50`, `entre 10 et 20`, `12,50 €`.
/// Typed without a currency, it is looked for in all of them.
final class AmountPart extends QueryPart {
  /// Creates the part; a missing bound is open.
  const new(
    super.start,
    super.end, {
    this.minCents,
    this.maxCents,
    this.currency,
  });

  /// The smallest amount, in hundredths whatever the currency.
  final int? minCents;

  /// The largest amount, in hundredths.
  final int? maxCents;

  /// The currency typed with it, `null` without one.
  final Currency? currency;
}

/// Days: `novembre`, `hier`, `depuis mars 2025`.
final class DatePart extends QueryPart {
  /// Creates the part; a missing bound is open.
  const new(super.start, super.end, {this.from, this.to});

  /// The first day.
  final DateTime? from;

  /// The last day.
  final DateTime? to;
}

/// The direction of the money: `revenus`, `dépenses`.
final class DirectionPart extends QueryPart {
  /// Creates the part.
  const new(super.start, super.end, {required this.incoming});

  /// Whether the money comes in.
  final bool incoming;
}

/// A search in the transactions, written as people think of it:
/// `carrefour novembre > 50 €`.
///
/// French and English words are understood. What is between quotes is only
/// looked for in the texts.
@immutable
final class TransactionQuery {
  const new _(this.text, this.words, this.parts);

  /// Reads [text]; [today] tells which days `hier` or `novembre` mean.
  factory parse(String text, {required DateTime today}) =>
      _Parser(text, DateTime(today.year, today.month, today.day)).parse();

  /// The search that finds [text] itself, quoted when a part of it reads as
  /// an amount, days or a direction (`Avril Beauté`).
  static String exactly(String text, {required DateTime today}) =>
      TransactionQuery.parse(text, today: today).parts.isEmpty
      ? text
      : '"${text.replaceAll('"', ' ')}"';

  /// The search as typed.
  final String text;

  /// The words to find in the texts of a transaction, without accents.
  final List<String> words;

  /// The parts understood as an amount, days or a direction.
  final List<QueryPart> parts;

  /// Whether everything passes.
  bool get isEmpty => words.isEmpty && parts.isEmpty;

  /// The search without [part], as the user would retype it.
  String without(QueryPart part) =>
      '${text.substring(0, part.start)} ${text.substring(part.end)}'
          .replaceAll(RegExp(' +'), ' ')
          .trim();

  /// Whether [transaction], whose texts are [searchable] (see
  /// [foldText]), is looked for.
  bool matches(AccountTransaction transaction, String searchable) {
    final Money(cents: minor, :currency) = transaction.amount;
    // As it is typed: a yen has no hundredths.
    final cents = minor.abs() * (currency.decimalDigits == 0 ? 100 : 1);
    final day = transaction.bookedAt;
    for (final part in parts) {
      final passes = switch (part) {
        AmountPart(:final minCents, :final maxCents, currency: final typed) =>
          (typed == null || typed == currency) &&
              (minCents == null || cents >= minCents) &&
              (maxCents == null || cents <= maxCents),
        DatePart(:final from, :final to) =>
          (from == null || !day.isBefore(from)) &&
              (to == null || !day.isAfter(to)),
        DirectionPart(:final incoming) =>
          transaction.amount.isNegative != incoming,
      };
      if (!passes) return false;
    }
    for (final word in words) {
      // A bare number is an amount as well as a text.
      if (!searchable.contains(word) && int.tryParse(word) != cents ~/ 100) {
        return false;
      }
    }
    return true;
  }
}

class _Token {
  const new(this.text, this.start, this.end, {this.quoted = false});

  /// Lower case, without accents.
  final String text;
  final int start;
  final int end;
  final bool quoted;
}

/// What was typed for an amount; plain when it may as well be a text.
typedef _Number = ({int cents, Currency? currency, int next, bool plain});

class _Parser {
  new(this._text, this._today) : _tokens = _tokenize(_text);

  final String _text;
  final DateTime _today;
  final List<_Token> _tokens;

  static final _pieces = RegExp(r'"([^"]*)"?|[<>]=?|[^\s"<>]+');

  /// The currencies as they are typed, by code.
  static const _codes = {
    '€': 'EUR', 'eur': 'EUR', 'euro': 'EUR', 'euros': 'EUR', //
    r'$': 'USD', 'usd': 'USD', '£': 'GBP', 'gbp': 'GBP', 'chf': 'CHF',
    'cad': 'CAD', '¥': 'JPY', 'jpy': 'JPY', 'sek': 'SEK', 'pln': 'PLN',
  };
  static final String _typed = _codes.keys.map(RegExp.escape).join('|');
  static final _amount = RegExp('^(\\d{1,9})(?:[.,](\\d{1,2}))?($_typed)?\$');
  static final _group = RegExp('^(\\d{3})(?:[.,](\\d{1,2}))?($_typed)?\$');
  static final _year = RegExp(r'^20\d\d$');
  static final _dayOfMonth = RegExp(r'^(\d{1,2})(?:er|st|nd|rd|th)?$');
  static final _slashedDate = RegExp(
    r'^(\d{1,2})/(\d{1,2})(?:/(\d{4}|\d{2}))?$',
  );

  static const _months = {
    'janvier': 1, 'janv': 1, 'january': 1, 'jan': 1, //
    'fevrier': 2, 'fevr': 2, 'fev': 2, 'february': 2, 'feb': 2,
    'mars': 3, 'march': 3,
    'avril': 4, 'avr': 4, 'april': 4, 'apr': 4,
    'mai': 5, 'may': 5,
    'juin': 6, 'june': 6,
    'juillet': 7, 'juil': 7, 'july': 7, 'jul': 7,
    'aout': 8, 'august': 8, 'aug': 8,
    'septembre': 9, 'sept': 9, 'september': 9, 'sep': 9,
    'octobre': 10, 'oct': 10, 'october': 10,
    'novembre': 11, 'nov': 11, 'november': 11,
    'decembre': 12, 'dec': 12, 'december': 12,
  };

  /// Words before an amount, longest first.
  static const _above = [
    ['superieur', 'a'],
    ['plus', 'de'],
    ['au', 'moins'],
    ['more', 'than'],
    ['at', 'least'],
    ['over'],
    ['>='],
    ['>'],
  ];
  static const _below = [
    ['inferieur', 'a'],
    ['moins', 'de'],
    ['au', 'plus'],
    ['less', 'than'],
    ['at', 'most'],
    ['under'],
    ['<='],
    ['<'],
  ];

  static const _incoming = {'revenus', 'revenu', 'rentrees', 'income'};
  static const _outgoing = {'depenses', 'expenses', 'spending'};

  /// Words that only link the others.
  static const _fillers = {
    'a', 'au', 'chez', 'de', 'des', 'du', 'en', 'la', 'le', 'les', 'et', //
    'at', 'from', 'in', 'the',
  };

  static List<_Token> _tokenize(String text) => [
    for (final match in _pieces.allMatches(text))
      if (match.group(1) case final quoted?)
        _Token(foldText(quoted.trim()), match.start, match.end, quoted: true)
      else
        _Token(foldText(match.group(0)!), match.start, match.end),
  ];

  TransactionQuery parse() {
    final words = <String>[];
    final fillers = <String>[];
    final parts = <QueryPart>[];
    var index = 0;
    while (index < _tokens.length) {
      final token = _tokens[index];
      final found = token.quoted
          ? null
          : _amountAt(index) ?? _datesAt(index) ?? _directionAt(index);
      if (found != null) {
        parts.add(found.part);
        index = found.next;
        continue;
      }
      if (token.text.isNotEmpty) {
        (_fillers.contains(token.text) && !token.quoted ? fillers : words).add(
          token.text,
        );
      }
      index++;
    }
    // Only linking words: they are what is looked for.
    return TransactionQuery._(
      _text,
      words.isEmpty && parts.isEmpty ? fillers : words,
      parts,
    );
  }

  /// Whether the tokens from [index] are [words].
  bool _isAt(int index, List<String> words) {
    if (index + words.length > _tokens.length) return false;
    for (final (offset, word) in words.indexed) {
      final token = _tokens[index + offset];
      if (token.quoted || token.text != word) return false;
    }
    return true;
  }

  int? _afterAny(int index, List<List<String>> choices) {
    for (final words in choices) {
      if (_isAt(index, words)) return index + words.length;
    }
    return null;
  }

  /// The amount written at [index]: `50`, `12,50`, `1 234,56 €`.
  _Number? _numberAt(int index) {
    if (index >= _tokens.length || _tokens[index].quoted) return null;
    final match = _amount.firstMatch(_tokens[index].text);
    if (match == null) return null;
    final whole = StringBuffer(match.group(1)!);
    var decimals = match.group(2);
    var currency = match.group(3);
    var next = index + 1;
    while (decimals == null && currency == null && next < _tokens.length) {
      final group = whole.length > 3 && next == index + 1
          ? null
          : _group.firstMatch(_tokens[next].text);
      if (group == null || _tokens[next].quoted) break;
      whole.write(group.group(1));
      decimals = group.group(2);
      currency = group.group(3);
      next++;
    }
    if (currency == null &&
        next < _tokens.length &&
        !_tokens[next].quoted &&
        _codes.containsKey(_tokens[next].text)) {
      currency = _tokens[next].text;
      next++;
    }
    return (
      cents:
          int.parse('$whole') * 100 +
          int.parse((decimals ?? '').padRight(2, '0')),
      currency: currency == null ? null : Currency.fromCode(_codes[currency]!),
      next: next,
      plain: decimals == null && currency == null,
    );
  }

  ({QueryPart part, int next})? _amountAt(int index) {
    ({QueryPart part, int next}) found(
      int next, {
      required Currency? currency,
      int? min,
      int? max,
    }) => (
      part: AmountPart(
        _tokens[index].start,
        _tokens[next - 1].end,
        minCents: min,
        maxCents: max,
        currency: currency,
      ),
      next: next,
    );

    if (_afterAny(index, _above) case final after?) {
      final amount = _numberAt(after);
      return amount == null
          ? null
          : found(amount.next, currency: amount.currency, min: amount.cents);
    }
    if (_afterAny(index, _below) case final after?) {
      final amount = _numberAt(after);
      return amount == null
          ? null
          : found(amount.next, currency: amount.currency, max: amount.cents);
    }
    if (_isAt(index, ['entre']) || _isAt(index, ['between'])) {
      final low = _numberAt(index + 1);
      if (low == null ||
          !(_isAt(low.next, ['et']) || _isAt(low.next, ['and']))) {
        return null;
      }
      final high = _numberAt(low.next + 1);
      if (high == null) return null;
      final currency = high.currency ?? low.currency;
      // From euros to francs: no amount is between them.
      if (low.currency != null && low.currency != currency) return null;
      final (min, max) = low.cents <= high.cents
          ? (low.cents, high.cents)
          : (high.cents, low.cents);
      return found(high.next, currency: currency, min: min, max: max);
    }
    final exact = _numberAt(index);
    return exact == null || exact.plain
        ? null
        : found(
            exact.next,
            currency: exact.currency,
            min: exact.cents,
            max: exact.cents,
          );
  }

  ({QueryPart part, int next})? _directionAt(int index) {
    final token = _tokens[index];
    final incoming = _incoming.contains(token.text);
    if (!incoming && !_outgoing.contains(token.text)) return null;
    return (
      part: DirectionPart(token.start, token.end, incoming: incoming),
      next: index + 1,
    );
  }

  ({QueryPart part, int next})? _datesAt(int index) {
    final since = _isAt(index, ['depuis']) || _isAt(index, ['since']);
    final before = _isAt(index, ['avant']) || _isAt(index, ['before']);
    final linked =
        since || before || _isAt(index, ['en']) || _isAt(index, ['in']);
    final days = _daysAt(linked ? index + 1 : index);
    if (days == null) return null;
    final first = days.from;
    return (
      part: DatePart(
        _tokens[index].start,
        _tokens[days.next - 1].end,
        from: before ? null : first,
        to: before
            ? DateTime(first.year, first.month, first.day - 1)
            : since
            ? null
            : days.to,
      ),
      next: days.next,
    );
  }

  /// The days named at [index].
  ({DateTime from, DateTime to, int next})? _daysAt(int index) {
    if (index >= _tokens.length || _tokens[index].quoted) return null;
    final year = _today.year;
    final month = _today.month;
    DateTime day(int offset) => DateTime(year, month, _today.day + offset);
    final monday = 1 - _today.weekday;

    final named = <(List<List<String>>, DateTime, DateTime)>[
      (
        const [
          ["aujourd'hui"],
          ['aujourd’hui'],
          ['today'],
        ],
        day(0),
        day(0),
      ),
      (
        const [
          ['hier'],
          ['yesterday'],
        ],
        day(-1),
        day(-1),
      ),
      (
        const [
          ['cette', 'semaine'],
          ['this', 'week'],
        ],
        day(monday),
        day(monday + 6),
      ),
      (
        const [
          ['la', 'semaine', 'derniere'],
          ['semaine', 'derniere'],
          ['last', 'week'],
        ],
        day(monday - 7),
        day(monday - 1),
      ),
      (
        const [
          ['ce', 'mois-ci'],
          ['ce', 'mois'],
          ['this', 'month'],
        ],
        DateTime(year, month),
        DateTime(year, month + 1, 0),
      ),
      (
        const [
          ['le', 'mois', 'dernier'],
          ['mois', 'dernier'],
          ['last', 'month'],
        ],
        DateTime(year, month - 1),
        DateTime(year, month, 0),
      ),
      (
        const [
          ['cette', 'annee'],
          ['this', 'year'],
        ],
        DateTime(year),
        DateTime(year, 12, 31),
      ),
      (
        const [
          ["l'annee", 'derniere'],
          ['l’annee', 'derniere'],
          ['annee', 'derniere'],
          ["l'an", 'dernier'],
          ['last', 'year'],
        ],
        DateTime(year - 1),
        DateTime(year - 1, 12, 31),
      ),
    ];
    for (final (words, from, to) in named) {
      if (_afterAny(index, words) case final next?) {
        return (from: from, to: to, next: next);
      }
    }

    final token = _tokens[index].text;
    if (_year.hasMatch(token)) {
      final typed = int.parse(token);
      return (
        from: DateTime(typed),
        to: DateTime(typed, 12, 31),
        next: index + 1,
      );
    }
    if (_slashedDate.firstMatch(token) case final match?) {
      return _dayAt(
        int.parse(match.group(1)!),
        int.parse(match.group(2)!),
        match.group(3),
        index + 1,
      );
    }
    if (_monthAt(index) case final typed?) {
      final typedYear = _yearAt(index + 1);
      final inYear = typedYear ?? (typed > month ? year - 1 : year);
      return (
        from: DateTime(inYear, typed),
        to: DateTime(inYear, typed + 1, 0),
        next: index + (typedYear == null ? 1 : 2),
      );
    }
    final typedDay = _dayOfMonth.firstMatch(token);
    final typedMonth = _monthAt(index + 1);
    if (typedDay == null || typedMonth == null) return null;
    final typedYear = _yearAt(index + 2);
    return _dayAt(
      int.parse(typedDay.group(1)!),
      typedMonth,
      typedYear?.toString(),
      index + (typedYear == null ? 2 : 3),
    );
  }

  int? _monthAt(int index) => index < _tokens.length && !_tokens[index].quoted
      ? _months[_tokens[index].text.replaceAll('.', '')]
      : null;

  int? _yearAt(int index) =>
      index < _tokens.length && _year.hasMatch(_tokens[index].text)
      ? int.parse(_tokens[index].text)
      : null;

  /// One day; without a year, the latest one that is not to come.
  ({DateTime from, DateTime to, int next})? _dayAt(
    int day,
    int month,
    String? year,
    int next,
  ) {
    var typed = year == null
        ? _today.year
        : int.parse(year.length == 2 ? '20$year' : year);
    if (year == null && DateTime(typed, month, day).isAfter(_today)) typed--;
    final date = DateTime(typed, month, day);
    // The 31st of a shorter month, or a month that does not exist.
    if (date.month != month || date.day != day) return null;
    return (from: date, to: date, next: next);
  }
}
