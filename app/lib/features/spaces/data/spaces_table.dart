import 'package:drift/drift.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// Cached copy of the `public.spaces` rows visible to the signed-in user.
@DataClassName('SpaceRow')
class SpacesTable extends Table {
  @override
  String get tableName => 'spaces';

  TextColumn get id => text()();
  TextColumn get kind => textEnum<SpaceKind>()();
  TextColumn get name => text().nullable()();
  IntColumn get budgetMonthStartDay => integer()();
  BoolColumn get combinedView => boolean().withDefault(const Constant(false))();
  TextColumn get sharedExpenseMode => textEnum<SharedExpenseMode>().withDefault(
    Constant(SharedExpenseMode.commonBalanced.name),
  )();

  /// JSON object: the percentage of each member, by user id; null for
  /// equal parts.
  TextColumn get expenseSplit => text().nullable()();

  /// ISO 4217; null from a server that has no main currency yet.
  TextColumn get mainCurrency => text().nullable()();
  BoolColumn get mainCurrencyChosen =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
