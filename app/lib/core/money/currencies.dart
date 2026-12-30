import 'package:zeni/core/money/money.dart';

/// The codes of the currencies offered for an account kept by hand, the most
/// usual first.
const _offered = ['EUR', 'USD', 'GBP', 'CHF', 'CAD', 'JPY', 'SEK', 'PLN'];

/// The currencies to choose from, [main] first, then [others] (those the
/// space already has), then the usual ones; each once.
List<Currency> offeredCurrencies(
  Currency main, {
  Iterable<Currency> others = const [],
}) => [
  ...{main, ...mainFirst(others, main), ..._offered.map(Currency.fromCode)},
];

/// [currencies], each once: [main] first when it is one of them, then by
/// code.
List<Currency> mainFirst(Iterable<Currency> currencies, Currency main) =>
    {...currencies}.toList()..sort((a, b) {
      if ((a == main) != (b == main)) return a == main ? -1 : 1;
      return a.code.compareTo(b.code);
    });
