import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/spaces/data/space_dto.dart';
import 'package:zeni/features/spaces/data/spaces_remote_data_source.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

/// [SpacesRepository] backed by the drift cache and Supabase.
class DriftSpacesRepository implements SpacesRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final SpacesRemoteDataSource _remote;

  @override
  Stream<List<Space>> watchSpaces() => _database
      .select(_database.spacesTable)
      .watch()
      .map((rows) => [for (final row in rows) row.toEntity()]);

  @override
  Future<Result<void, Failure>> refresh() => guardRemote(() async {
    final spaces = await _remote.fetchAll();
    // Replace the whole set: a space the user left must disappear.
    await _database.transaction(() async {
      await _database.delete(_database.spacesTable).go();
      await _database.batch(
        (batch) => batch.insertAll(_database.spacesTable, [
          for (final dto in spaces)
            SpacesTableCompanion.insert(
              id: dto.id,
              kind: dto.kind,
              name: Value(dto.name),
              budgetMonthStartDay: dto.budgetMonthStartDay,
              combinedView: Value(dto.combinedView),
              sharedExpenseMode: Value(
                SharedExpenseModeCodec.parse(dto.sharedExpenseMode),
              ),
              expenseSplit: Value(
                dto.expenseSplit == null ? null : jsonEncode(dto.expenseSplit),
              ),
              mainCurrency: Value(dto.mainCurrency),
              mainCurrencyChosen: Value(dto.mainCurrencyChosen),
            ),
        ]),
      );
    });
  });
}

extension on SpaceRow {
  Space toEntity() => Space(
    id: id,
    kind: kind,
    name: name,
    budgetMonthStartDay: budgetMonthStartDay,
    combinedView: combinedView,
    sharedExpenseMode: sharedExpenseMode,
    expenseSplit: expenseSplit == null
        ? null
        : (jsonDecode(expenseSplit!) as Map<String, Object?>).map(
            (user, percent) => MapEntry(user, (percent! as num).toInt()),
          ),
    givenCurrency: mainCurrency == null
        ? null
        : Currency.fromCode(mainCurrency!),
    mainCurrencyChosen: mainCurrencyChosen,
  );
}
