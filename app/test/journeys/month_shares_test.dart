import 'package:flutter_test/flutter_test.dart';

import '../support/zeni_tester.dart';

/// The spending of a month, cut by category.
void main() {
  setUpAll(loadPhoneFonts);

  const line = 'Spending by category';

  testWidgets('the budgets lead to the spending by category', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.see('Housing first: 60%');
    await zeni.tap(line);
    await zeni.see('€1,438.40');
    await zeni.see('Housing');
    await zeni.see('€864.89');
    await zeni.see('Food');
    await zeni.see('10%');

    // A category leads to what was spent in it.
    await zeni.tap('Transport');
    await zeni.see(RegExp('Transport'));
    zeni.dontSee('Housing');
    await zeni.back();
    await zeni.see('Housing');
  });

  testWidgets('the arrows show the months around', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.tap(line);
    await zeni.tapIcon('Previous month');
    await zeni.see('November');
    zeni.dontSee('€1,438.40');
    // The budgets follow.
    await zeni.back();
    await zeni.see('November');
  });

  testWidgets('a group has its own', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tap(line);
    await zeni.see('Spent');
    zeni.dontSee('€1,438.40');
  });

  testWidgets('hidden amounts stay hidden', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tapIcon('Hide the amounts');
    await zeni.openTab('Budget');
    await zeni.tap(line);
    await zeni.see('Housing');
    zeni
      ..dontSee('€1,438.40')
      ..dontSee('€864.89');
  });
}
