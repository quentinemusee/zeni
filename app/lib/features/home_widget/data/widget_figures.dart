import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';

part 'widget_figures.g.dart';

/// Tells when the cache changes something the widget of the home screen shows.
class WidgetFigures {
  /// Creates the listener.
  const new(this._database);

  final AppDatabase _database;

  /// Emits after each change, until cancelled.
  Stream<void> changes() => _database.tableUpdates(
    TableUpdateQuery.onAllTables([
      _database.lastSyncTable,
      _database.spacesTable,
      _database.categoriesTable,
      _database.budgetMonthsTable,
      _database.monthSummariesTable,
      _database.budgetProgressTable,
      _database.balanceHeadersTable,
    ]),
  );
}

@Riverpod(keepAlive: true)
WidgetFigures widgetFigures(Ref ref) =>
    WidgetFigures(ref.watch(appDatabaseProvider));
