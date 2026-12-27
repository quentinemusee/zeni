import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/auth/data/drift_profile_repository.dart';
import 'package:zeni/features/auth/data/profile_dto.dart';
import 'package:zeni/features/auth/data/profile_remote_data_source.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';
import 'package:zeni/features/spaces/data/drift_spaces_repository.dart';
import 'package:zeni/features/spaces/data/space_dto.dart';
import 'package:zeni/features/spaces/data/spaces_remote_data_source.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

class MockProfileRemote extends Mock implements ProfileRemoteDataSource;

class MockSpacesRemote extends Mock implements SpacesRemoteDataSource;

void main() {
  late AppDatabase database;

  setUp(() => database = AppDatabase(NativeDatabase.memory()));
  tearDown(() => database.close());

  group('DriftProfileRepository', () {
    late MockProfileRemote remote;
    late DriftProfileRepository repository;

    setUp(() {
      remote = MockProfileRemote();
      repository = DriftProfileRepository(database, remote);
    });

    test('caches the fetched profile and streams it', () async {
      when(() => remote.fetch('u1')).thenAnswer(
        (_) async => ProfileDto.fromJson(const {
          'id': 'u1',
          'display_name': 'Léa Martin',
          'avatar_url': 'https://example.com/a.png',
          'locale': 'fr',
        }),
      );

      expect(await repository.watchProfile('u1').first, isNull);
      expect((await repository.refresh('u1')).isOk, isTrue);
      expect(
        await repository.watchProfile('u1').first,
        const UserProfile(
          id: 'u1',
          displayName: 'Léa Martin',
          avatarUrl: 'https://example.com/a.png',
          language: AppLanguage.french,
        ),
      );
    });

    test('updates the language remotely then locally', () async {
      when(
        () => remote.fetch('u1'),
      ).thenAnswer((_) async => const ProfileDto(id: 'u1', displayName: 'Léa'));
      when(() => remote.updateLocale('u1', 'en')).thenAnswer((_) async {});
      await repository.refresh('u1');

      final result = await repository.updateLanguage('u1', AppLanguage.english);

      expect(result.isOk, isTrue);
      expect(
        (await repository.watchProfile('u1').first)?.language,
        AppLanguage.english,
      );
    });

    test('updates the name remotely then locally', () async {
      when(
        () => remote.fetch('u1'),
      ).thenAnswer((_) async => const ProfileDto(id: 'u1', displayName: 'Léa'));
      when(() => remote.updateName('u1', 'Léo')).thenAnswer((_) async {});
      await repository.refresh('u1');

      expect((await repository.updateName('u1', 'Léo')).isOk, isTrue);
      expect((await repository.watchProfile('u1').first)?.displayName, 'Léo');
    });

    test('keeps what the user earns, and takes it back', () async {
      when(
        () => remote.fetch('u1'),
      ).thenAnswer((_) async => const ProfileDto(id: 'u1', displayName: 'Léa'));
      when(
        () => remote.updateIncome('u1', any(), isShown: any(named: 'isShown')),
      ).thenAnswer((_) async {});
      await repository.refresh('u1');

      const income = Money.eur(240000);
      await repository.updateIncome('u1', income, isShown: true);
      verify(() => remote.updateIncome('u1', 240000, isShown: true)).called(1);
      final profile = (await repository.watchProfile('u1').first)!;
      expect(profile.income, income);
      expect(profile.showsIncome, isTrue);

      await repository.updateIncome('u1', null, isShown: false);
      final after = (await repository.watchProfile('u1').first)!;
      expect(after.income, isNull);
      expect(after.showsIncome, isFalse);
    });

    test('returns a failure instead of throwing', () async {
      when(() => remote.fetch('u1')).thenThrow(Exception('boom'));
      expect(
        (await repository.refresh('u1')).failureOrNull,
        isA<UnexpectedFailure>(),
      );
    });
  });

  group('DriftSpacesRepository', () {
    late MockSpacesRemote remote;
    late DriftSpacesRepository repository;

    setUp(() {
      remote = MockSpacesRemote();
      repository = DriftSpacesRepository(database, remote);
    });

    test('replaces the cached spaces with the fetched ones', () async {
      when(remote.fetchAll).thenAnswer(
        (_) async => [
          SpaceDto.fromJson(const {
            'id': 's1',
            'kind': 'personal',
            'name': null,
            'budget_month_start_day': 1,
          }),
          const SpaceDto(
            id: 's2',
            kind: SpaceKind.shared,
            name: 'Home',
            budgetMonthStartDay: 25,
          ),
        ],
      );
      expect((await repository.refresh()).isOk, isTrue);
      expect(await repository.watchSpaces().first, hasLength(2));

      // The user left the shared space.
      when(remote.fetchAll).thenAnswer(
        (_) async => [
          const SpaceDto(
            id: 's1',
            kind: SpaceKind.personal,
            budgetMonthStartDay: 1,
          ),
        ],
      );
      await repository.refresh();
      expect(await repository.watchSpaces().first, const [
        Space(id: 's1', kind: SpaceKind.personal),
      ]);
    });
  });
}
