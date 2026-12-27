import 'package:drift/drift.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/guard.dart';
import 'package:zeni/features/auth/data/profile_remote_data_source.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';

/// [ProfileRepository] backed by the drift cache and Supabase.
class DriftProfileRepository implements ProfileRepository {
  /// Creates the repository.
  new(this._database, this._remote);

  final AppDatabase _database;
  final ProfileRemoteDataSource _remote;

  @override
  Stream<UserProfile?> watchProfile(String userId) {
    final query = _database.select(_database.profilesTable)
      ..where((row) => row.id.equals(userId));
    return query.watchSingleOrNull().map((row) => row?.toEntity());
  }

  @override
  Future<Result<void, Failure>> refresh(String userId) => guardRemote(() async {
    final dto = await _remote.fetch(userId);
    await _database
        .into(_database.profilesTable)
        .insertOnConflictUpdate(
          ProfilesTableCompanion.insert(
            id: dto.id,
            displayName: dto.displayName,
            avatarUrl: Value(dto.avatarUrl),
            locale: Value(dto.locale),
            monthlyIncomeCents: Value(dto.monthlyIncomeCents),
            incomeVisible: dto.incomeVisible,
          ),
        );
  });

  @override
  Future<Result<void, Failure>> updateName(String userId, String name) =>
      guardRemote(() async {
        await _remote.updateName(userId, name);
        await _update(userId, ProfilesTableCompanion(displayName: Value(name)));
      });

  @override
  Future<Result<void, Failure>> updateLanguage(
    String userId,
    AppLanguage language,
  ) => guardRemote(() async {
    await _remote.updateLocale(userId, language.code);
    await _update(userId, ProfilesTableCompanion(locale: Value(language.code)));
  });

  @override
  Future<Result<void, Failure>> updateIncome(
    String userId,
    Money? income, {
    required bool isShown,
  }) => guardRemote(() async {
    await _remote.updateIncome(userId, income?.cents, isShown: isShown);
    await _update(
      userId,
      ProfilesTableCompanion(
        monthlyIncomeCents: Value(income?.cents),
        incomeVisible: Value(isShown),
      ),
    );
  });

  Future<void> _update(String userId, ProfilesTableCompanion changes) =>
      (_database.update(
        _database.profilesTable,
      )..where((row) => row.id.equals(userId))).write(changes);
}

extension on ProfileRow {
  UserProfile toEntity() => UserProfile(
    id: id,
    displayName: displayName,
    avatarUrl: avatarUrl,
    language: AppLanguage.fromCode(locale),
    income: monthlyIncomeCents == null ? null : Money.eur(monthlyIncomeCents!),
    showsIncome: incomeVisible,
  );
}
