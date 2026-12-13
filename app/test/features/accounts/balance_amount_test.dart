import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/presentation/balance_amount.dart';

import '../../helpers/pump_app.dart';

void main() {
  Future<void> pump(WidgetTester tester, Money balance, Money? expected) =>
      tester.pumpApp(
        Scaffold(
          body: BalanceAmount(balance: balance, expected: expected),
        ),
      );

  testWidgets('the lower expected balance comes first', (tester) async {
    await pump(tester, const Money.eur(150000), const Money.eur(140000));
    expect(find.text('€1,400.00'), findsOneWidget);
    expect(find.text('Booked: €1,500.00'), findsOneWidget);
  });

  testWidgets('a higher expected balance stays second', (tester) async {
    await pump(tester, const Money.eur(150000), const Money.eur(160000));
    expect(find.text('€1,500.00'), findsOneWidget);
    expect(find.text('Upcoming: €1,600.00'), findsOneWidget);
  });

  testWidgets('one amount when both are equal or unknown', (tester) async {
    await pump(tester, const Money.eur(150000), const Money.eur(150000));
    expect(find.text('€1,500.00'), findsOneWidget);
    expect(find.textContaining(':'), findsNothing);

    await pump(tester, const Money.eur(150000), null);
    expect(find.text('€1,500.00'), findsOneWidget);
    expect(find.textContaining(':'), findsNothing);
  });
}
