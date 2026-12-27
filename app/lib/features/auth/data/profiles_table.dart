import 'package:drift/drift.dart';

/// Cached copy of `public.profiles` for the signed-in user.
@DataClassName('ProfileRow')
class ProfilesTable extends Table {
  @override
  String get tableName => 'profiles';

  TextColumn get id => text()();
  TextColumn get displayName => text()();
  TextColumn get avatarUrl => text().nullable()();
  TextColumn get locale => text().nullable()();
  IntColumn get monthlyIncomeCents => integer().nullable()();
  BoolColumn get incomeVisible => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
