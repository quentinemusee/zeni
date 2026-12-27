import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/features/home_widget/data/widget_figures.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

void main() {
  test('the widget only follows what it shows', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    var changes = 0;
    final following = WidgetFigures(database)
        .changes()
        .listen((_) => changes++);
    addTearDown(following.cancel);

    await database
        .into(database.spacesTable)
        .insert(
          SpacesTableCompanion.insert(
            id: 'space',
            kind: SpaceKind.personal,
            budgetMonthStartDay: 1,
          ),
        );
    await pumpEventQueue();
    expect(changes, 1);

    await database.delete(database.budgetProgressTable).go();
    await database
        .update(database.spacesTable)
        .write(const SpacesTableCompanion(name: Value('Maison')));
    await pumpEventQueue();
    expect(changes, greaterThan(1));

    // Its amounts come from the server, not from the transactions.
    changes = 0;
    await database.customUpdate(
      'DELETE FROM transactions',
      updates: {database.transactionsTable},
      updateKind: UpdateKind.delete,
    );
    await pumpEventQueue();
    expect(changes, 0);
  });
}
