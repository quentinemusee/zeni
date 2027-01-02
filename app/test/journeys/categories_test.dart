import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, Offset;

import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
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
    // Every icon is in a list of its own, which a word searches.
    await zeni.tap('Icon');
    await zeni.type('Search an icon', 'wat');
    await zeni.tapOn(find.bySemanticsLabel('Drop, water'));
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

  testWidgets('a category moves into another, and out of it', (tester) async {
    final zeni = await open(tester);
    await zeni.tap('Food');
    await zeni.tap('Restaurants');
    await zeni.tap('In Food');
    await zeni.see('Where to put it?');
    await zeni.tap('Leisure');
    // It takes the color of where it goes.
    await zeni.tap('Save');
    expect(
      byKey(zeni, 'restaurants'),
      containsPair('parent_id', byKey(zeni, 'leisure')['id']),
    );
    expect(
      byKey(zeni, 'restaurants'),
      containsPair('color', byKey(zeni, 'leisure')['color']),
    );

    // It becomes a main one.
    await zeni.tap('Leisure');
    await zeni.tap('Restaurants');
    await zeni.tap('In Leisure');
    await zeni.tap('Main category');
    await zeni.tap('Save');
    expect(byKey(zeni, 'restaurants'), containsPair('parent_id', null));

    // What has subcategories stays where it is.
    await zeni.tap('Edit');
    await zeni.see('It has subcategories: it stays a main category');
  });

  testWidgets('a group that changes color takes its subcategories along', (
    tester,
  ) async {
    final zeni = await open(tester);
    await zeni.tap('Housing');
    await zeni.tap('Edit');
    await zeni.tapOn(find.bySemanticsLabel('Color 9'));
    await zeni.tap('Save');
    expect(byKey(zeni, 'housing'), containsPair('color', '#43A047'));
    expect(byKey(zeni, 'rent'), containsPair('color', '#43A047'));
    // Not the ones of the other groups.
    expect(byKey(zeni, 'groceries'), containsPair('color', '#FB8C00'));
  });

  testWidgets('the list of the categories offers to create one at once', (
    tester,
  ) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Change the category');
    // Without typing anything.
    await zeni.tap('New category');
    await zeni.type('Name', 'Pottery');
    await zeni.tap('Main category');
    await zeni.tap('Leisure');
    await zeni.tap('Icon');
    await zeni.type('Search an icon', 'zzz');
    await zeni.see('No icon matches');
    await zeni.type('zzz', 'palette');
    await zeni.tapOn(find.bySemanticsLabel('Palette, hobbies'));
    await zeni.tap('Save');
    final pottery = saved(zeni, (row) => row['name'] == 'Pottery')!;
    expect(pottery, containsPair('icon', 'palette'));
    expect(pottery, containsPair('parent_id', byKey(zeni, 'leisure')['id']));
    expect(pottery, containsPair('color', byKey(zeni, 'leisure')['color']));
    // The operation is sorted into it.
    expect(
      zeni.server.data.transactions.where(
        (row) => row['category_id'] == pottery['id'],
      ),
      isNotEmpty,
    );
  });

  testWidgets('sorting creates the category that is missing', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.tap('8 transactions to sort');
    await zeni.see('Le Comptoir');
    await zeni.tap('Another category');
    await zeni.type('Find or create a category', 'Lunch');
    // Its form asks where it goes, its icon and its color.
    await zeni.tap('Create “Lunch”');
    await zeni.see('Main category');
    zeni.server.offline = true;
    await zeni.tap('Save');
    await zeni.see(offline);
    zeni.server.offline = false;
    await zeni.tap('Save');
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
    await zeni.tap('Save');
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

  group('in a shared space', () {
    Future<ZeniTester> openShared(WidgetTester tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tap('Maison');
      await zeni.openTab('Transactions');
      await zeni.tapIcon('Show menu');
      await zeni.tap('Categories');
      return zeni;
    }

    /// What the user created or copied under [parent], or at the first level.
    List<Object?> own(ZeniTester zeni, {Object? parent}) => [
      for (final row in zeni.server.data.categories)
        if (row['space_id'] == DemoHousehold.meSpace &&
            row['name_key'] == null &&
            row['parent_id'] == parent)
          row['name'],
    ];

    testWidgets('a category tells who created it, and is copied in one tap', (
      tester,
    ) async {
      final zeni = await openShared(tester);
      await zeni.see('Created by Alex Martin · Plantes, Outils');
      await zeni.tap('Jardin');
      await zeni.tap('Edit');
      await zeni.tap('Add to my categories');
      await zeni.see('In your categories');
      zeni.dontSee('Add to my categories');
      expect(own(zeni), ['Jardin']);
      final garden = saved(zeni, (row) => row['name'] == 'Jardin')!;
      expect(garden, containsPair('color', '#43A047'));
      expect(garden, containsPair('icon', 'park'));
      expect(own(zeni, parent: garden['id']), ['Plantes', 'Outils']);

      // A second tap has nothing left to do.
      final calls = zeni.server.calls.length;
      await zeni.tap('In your categories');
      expect(zeni.server.calls, hasLength(calls));

      // The copy lives its own life: Alex changes theirs, it stays.
      zeni.server.data.categories
        ..removeWhere(
          (row) => row['id'] == DemoHousehold.category('space-home', 'Outils'),
        )
        ..firstWhere(
          (row) => row['id'] == DemoHousehold.category('space-home', 'Jardin'),
        )['name'] = 'Potager';
      await zeni.back();
      await zeni.back();
      await zeni.openTab('Home');
      await zeni.tap('Personal');
      await zeni.openTab('Transactions');
      await zeni.tapIcon('Show menu');
      await zeni.tap('Categories');
      await zeni.see('Jardin');
      await zeni.see('Plantes, Outils');
      zeni.dontSee(RegExp('Created by'));
    });

    testWidgets('a subcategory is copied in the same place', (tester) async {
      final zeni = await openShared(tester);
      await zeni.tap('Jardin');
      await zeni.tap('Outils');
      await zeni.tap('Add to my categories');
      await zeni.see('In your categories');
      final garden = saved(zeni, (row) => row['name'] == 'Jardin')!;
      expect(own(zeni, parent: garden['id']), ['Outils']);

      // The rest of the category is still to copy.
      await zeni.back();
      await zeni.tap('Edit');
      await zeni.tap('Add to my categories');
      await zeni.see('In your categories');
      expect(own(zeni), ['Jardin']);
      expect(own(zeni, parent: garden['id']), ['Outils', 'Plantes']);
    });

    testWidgets('a copy that is cut short ends the next time', (tester) async {
      final zeni = await openShared(tester);
      await zeni.tap('Jardin');
      await zeni.tap('Edit');
      final functions = zeni.server.functions;
      final create = functions['create_category']!;
      functions['create_category'] = FakeFunction(
        create.parameters,
        returns: create.returns,
        (p) {
          zeni.server.offline = true;
          return create.run(p);
        },
      );
      await zeni.tap('Add to my categories');
      await zeni.see(offline);
      expect(own(zeni), ['Jardin']);

      functions['create_category'] = create;
      zeni.server.offline = false;
      await zeni.tap('Add to my categories');
      await zeni.see('In your categories');
      zeni.dontSee(offline);
      final garden = saved(zeni, (row) => row['name'] == 'Jardin')!;
      expect(own(zeni), ['Jardin']);
      expect(own(zeni, parent: garden['id']), ['Plantes', 'Outils']);
    });

    testWidgets('only what the others created tells it', (tester) async {
      final zeni = await openShared(tester);
      await zeni.tap('New category');
      await zeni.type('Name', 'Garage');
      await zeni.tap('Save');
      await zeni.tap('Garage');
      expect(find.textContaining('Created by'), findsOneWidget);
      // One's own, in the group, is not among the personal ones either.
      await zeni.tap('Edit');
      await zeni.see('Add to my categories');
      await zeni.back();
      // The default ones are everywhere.
      await zeni.tap('Housing');
      await zeni.tap('Energy');
      await zeni.see('Hide');
      zeni
        ..dontSee('Add to my categories')
        ..dontSee('In your categories');
    });

    testWidgets('sorting tells who created a category', (tester) async {
      final zeni = await ZeniTester.start(tester);
      await zeni.tap('Maison');
      await zeni.openTab('Transactions');
      await zeni.tap(RegExp('^Grand Frais'));
      await zeni.tap('Category');
      await zeni.see('Jardin');
      await zeni.see('Created by Alex Martin');
      await zeni.type('Find or create a category', 'plan');
      await zeni.see('In Jardin · Created by Alex Martin');
      await zeni.tap('Plantes');
    });
  });

  testWidgets('a category can show a dog or a cat', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Show menu');
    await zeni.tap('Categories');
    await zeni.tap('New category');
    await zeni.type('Name', 'Vet');
    await zeni.tap('Icon');
    await zeni.type('Search an icon', 'dog');
    await zeni.tapOn(find.bySemanticsLabel('Dog'));
    await zeni.tap('Save');
    final vet = zeni.server.data.categories.firstWhere(
      (row) => row['name'] == 'Vet',
    );
    expect(vet, containsPair('icon', 'animal_dog'));
  });

  testWidgets('a category takes any color, by its code', (tester) async {
    final zeni = await ZeniTester.start(tester);
    await zeni.openTab('Transactions');
    await zeni.tapIcon('Show menu');
    await zeni.tap('Categories');
    await zeni.tap('New category');
    await zeni.type('Name', 'Pottery');
    await zeni.tapOn(find.bySemanticsLabel('Another color'));
    await zeni.see('Exact color');
    await zeni.type('Color code', '12ab9c');
    await zeni.tap('Use this color');
    await zeni.tap('Save');
    final pottery = zeni.server.data.categories.firstWhere(
      (row) => row['name'] == 'Pottery',
    );
    expect(pottery, containsPair('color', '#12AB9C'));
    // Shown at once, before the server is read again.
    await zeni.see('Pottery');
  });
}
