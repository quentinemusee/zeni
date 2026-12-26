import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, Offset;

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/zeni_tester.dart';

/// Making the categories one's own, and creating one on the way.
void main() {
  setUpAll(loadPhoneFonts);

  const offline = 'No connection. Check your network and try again.';

  Future<ZeniTester> open(WidgetTester tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Show menu');
    await zeni.tap('Categories');
    return zeni;
  }

  Row? saved(ZeniTester zeni, bool Function(Row row) test) => zeni
      .server
      .data
      .categories
      .where((row) => row['space_id'] == DemoHousehold.meSpace)
      .where(test)
      .firstOrNull;

  Row byKey(ZeniTester zeni, String key) =>
      saved(zeni, (row) => row['name_key'] == key)!;

  Finder handleOf(String name) => find.descendant(
    of: find.widgetWithText(ListTile, name),
    matching: find.byTooltip('Move'),
  );

  bool isAbove(WidgetTester tester, String first, String second) =>
      tester.getCenter(find.text(first)).dy <
      tester.getCenter(find.text(second)).dy;

  testWidgets('a category opens on its subcategories, to change them', (
    tester,
  ) async {
    final zeni = await open(tester);
    // What it holds shows without opening it.
    await zeni.see(RegExp('^Rent, Energy, '));
    await zeni.tap('Housing');
    await zeni.tap('Energy');
    await zeni.type('Name', 'Electricity');
    await zeni.tapOn(find.bySemanticsLabel('Color 5'));
    await zeni.tapOn(find.bySemanticsLabel('Icon 18'));
    await zeni.tap('Save');
    await zeni.see('Electricity');
    expect(byKey(zeni, 'energy'), containsPair('name', 'Electricity'));
    expect(byKey(zeni, 'energy'), containsPair('color', '#3949AB'));
    expect(byKey(zeni, 'energy'), containsPair('icon', 'water_drop'));

    // Its first name makes it follow the language again.
    await zeni.tap('Electricity');
    await zeni.type('Name', 'Energy');
    await zeni.tapOn(find.bySemanticsLabel('No color'));
    await zeni.tap('Save');
    expect(byKey(zeni, 'energy'), containsPair('name', null));
    expect(byKey(zeni, 'energy'), containsPair('color', null));

    // A second tap closes it, another category too.
    await zeni.see('Rent');
    await zeni.tap('Housing');
    zeni.dontSee('Rent');
    await zeni.tap('Housing');
    await zeni.see('Rent');
    await zeni.tap('Food');
    zeni.dontSee('Rent');
    await zeni.see('Restaurants');
  });

  testWidgets('categories move by their handle', (tester) async {
    final zeni = await open(tester);
    await zeni.see('Housing');
    expect(isAbove(tester, 'Housing', 'Food'), isTrue);
    await zeni.drag(handleOf('Food'), const Offset(0, -90));
    expect(isAbove(tester, 'Food', 'Housing'), isTrue);
    expect(
      byKey(zeni, 'food')['position']! as int,
      lessThan(byKey(zeni, 'housing')['position']! as int),
    );

    await zeni.tap('Housing');
    await zeni.see('Rent');
    expect(isAbove(tester, 'Rent', 'Energy'), isTrue);
    await zeni.drag(handleOf('Rent'), const Offset(0, 70));
    expect(isAbove(tester, 'Energy', 'Rent'), isTrue);
    expect(byKey(zeni, 'energy'), containsPair('position', 0));

    // Still so the next time.
    await zeni.back();
    await zeni.tapIcon('Show menu');
    await zeni.tap('Categories');
    await zeni.see('Housing');
    expect(isAbove(tester, 'Food', 'Housing'), isTrue);
  });

  testWidgets('a move that fails goes back, and says why', (tester) async {
    final zeni = await open(tester);
    zeni.server.offline = true;
    await zeni.drag(handleOf('Food'), const Offset(0, -90));
    await zeni.see(offline);
    expect(isAbove(tester, 'Housing', 'Food'), isTrue);
  });

  testWidgets('a category is created, completed, then deleted', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('New category');
    await zeni.type('Name', 'Garden');
    await zeni.tapOn(find.bySemanticsLabel('Color 9'));
    await zeni.tap('Save');
    await zeni.tap('Garden');
    await zeni.tap('Subcategory');
    // A subcategory starts with the look of its category.
    await zeni.see('In Garden');
    await zeni.type('Name', 'Flowers');
    await zeni.tap('Save');
    await zeni.see('Flowers');
    final garden = saved(zeni, (row) => row['name'] == 'Garden')!;
    final flowers = saved(zeni, (row) => row['name'] == 'Flowers')!;
    expect(flowers, containsPair('parent_id', garden['id']));
    expect(flowers, containsPair('color', '#43A047'));

    await zeni.tap('Edit');
    await zeni.tap('Delete');
    await zeni.see(
      'Delete Garden? Its transactions will be sorted again automatically.',
    );
    await zeni.tap('Cancel');
    await zeni.tap('Delete');
    await zeni.tapOn(find.text('Delete').last);
    zeni
      ..dontSee('Garden')
      ..dontSee('Flowers');
    expect(saved(zeni, (row) => row['name'] == 'Flowers'), isNull);
  });

  testWidgets('a default category hides, and a search still finds it', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('Leisure');
    await zeni.tap('Sport');
    // Every space has it: it cannot be deleted.
    zeni.dontSee('Delete');
    await zeni.tap('Hide');
    await zeni.see('Hidden');
    expect(byKey(zeni, 'sport'), containsPair('hidden', true));

    await zeni.back();
    await zeni.tap('Le Comptoir');
    await zeni.tap('Category');
    await zeni.see('Leisure');
    await zeni.see('Culture');
    zeni.dontSee('Sport');
    await zeni.type('Find or create a category', 'spor');
    await zeni.see('In Leisure');
    await zeni.see('Create “spor”');
    await zeni.type('spor', 'SPORT');
    zeni.dontSee(RegExp('Create'));
    await zeni.tap('Sport');
  });

  testWidgets('sorting creates the category that is missing', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('8 transactions to sort');
    await zeni.see('Le Comptoir');
    await zeni.tap('Another category');
    await zeni.type('Find or create a category', 'Lunch');
    zeni.server.offline = true;
    await zeni.tap('Create “Lunch”');
    await zeni.see(offline);
    zeni.server.offline = false;
    await zeni.tap('Create “Lunch”');
    await zeni.see('Le Comptoir: Lunch');
    await zeni.wait(const Duration(seconds: 5));
    final lunch = saved(zeni, (row) => row['name'] == 'Lunch')!;
    expect(
      zeni.server.data.transactions.where(
        (row) => row['category_id'] == lunch['id'],
      ),
      hasLength(3),
    );
  });

  testWidgets('a limit can be put on a category just created', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Budget');
    await zeni.tapIcon('Add a goal');
    await zeni.tap('Limit a spending');
    await zeni.tap('What to limit?');
    await zeni.see('All spending');
    await zeni.type('Find or create a category', 'Pottery');
    zeni.dontSee('All spending');
    await zeni.tap('Create “Pottery”');
    await zeni.see('Pottery');
    await zeni.type('Monthly limit', '40');
    await zeni.tap('Save');
    await zeni.see('Pottery');
    final pottery = saved(zeni, (row) => row['name'] == 'Pottery')!;
    expect(
      zeni.server.limitOf(DemoHousehold.meSpace, '${pottery['id']}'),
      isNotNull,
    );
  });
}
