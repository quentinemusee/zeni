import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';

void main() {
  final chf = Currency('CHF');
  final usd = Currency('USD');

  test('puts the main currency first, then the others by code, each once', () {
    expect(mainFirst([usd, Currency.eur, chf, usd], Currency.eur), [
      Currency.eur,
      chf,
      usd,
    ]);
    expect(mainFirst([usd, Currency.eur, chf], usd), [usd, chf, Currency.eur]);
    // The main one is not added to those there are.
    expect(mainFirst([usd, chf], Currency.eur), [chf, usd]);
    expect(mainFirst(const [], Currency.eur), isEmpty);
  });

  test('offers the main currency, those of the space, then the usual ones', () {
    final nok = Currency('NOK');
    final offered = offeredCurrencies(chf, others: [nok, Currency.eur]);
    expect(offered.take(3), [chf, Currency.eur, nok]);
    expect(offered, contains(usd));
    expect(offered.toSet().length, offered.length);
    expect(offeredCurrencies(Currency.eur).first, Currency.eur);
  });
}
