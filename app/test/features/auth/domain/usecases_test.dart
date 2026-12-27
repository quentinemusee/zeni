import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/usecases/change_income.dart';
import 'package:zeni/features/auth/domain/usecases/change_language.dart';
import 'package:zeni/features/auth/domain/usecases/change_name.dart';
import 'package:zeni/features/auth/domain/usecases/sync_user_data.dart';

import '../../../helpers/fakes.dart';

void main() {
  late MockAuthRepository auth;
  late MockProfileRepository profile;
  late MockSpacesRepository spaces;
  late SyncUserData sync;

  setUpAll(registerFallbacks);

  setUp(() {
    auth = MockAuthRepository();
    profile = MockProfileRepository();
    spaces = MockSpacesRepository();
    sync = SyncUserData(auth, profile, spaces);
    when(() => auth.currentUserId).thenReturn('u1');
    when(() => profile.refresh(any())).thenAnswer((_) async => const Ok(null));
    when(() => spaces.refresh()).thenAnswer((_) async => const Ok(null));
  });

  group('SyncUserData', () {
    test('refreshes the profile and the spaces', () async {
      expect(await sync(), const Ok<void, Failure>(null));
      verify(() => profile.refresh('u1')).called(1);
      verify(() => spaces.refresh()).called(1);
    });

    test('fails when signed out', () async {
      when(() => auth.currentUserId).thenReturn(null);
      expect(await sync(), const Err<void, Failure>(UnauthorizedFailure()));
      verifyNever(() => spaces.refresh());
    });

    test('returns the first failure', () async {
      when(() => spaces.refresh())
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect(await sync(), const Err<void, Failure>(NetworkFailure()));
    });
  });

  group('ChangeLanguage', () {
    test('saves the language of the signed-in user', () async {
      when(() => profile.updateLanguage(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      final result = await ChangeLanguage(auth, profile)(AppLanguage.french);
      expect(result.isOk, isTrue);
      verify(() => profile.updateLanguage('u1', AppLanguage.french)).called(1);
    });

    test('fails when signed out', () async {
      when(() => auth.currentUserId).thenReturn(null);
      expect(
        await ChangeLanguage(auth, profile)(AppLanguage.english),
        const Err<void, Failure>(UnauthorizedFailure()),
      );
    });
  });

  group('ChangeName', () {
    test('saves the name of the signed-in user, without its margins', () async {
      when(() => profile.updateName(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      expect((await ChangeName(auth, profile)(' Camille ')).isOk, isTrue);
      verify(() => profile.updateName('u1', 'Camille')).called(1);
    });

    test('refuses a name nobody could read', () async {
      for (final name in ['', '  ', 'a' * (ChangeName.maxLength + 1)]) {
        expect(
          await ChangeName(auth, profile)(name),
          const Err<void, Failure>(InvalidInputFailure()),
        );
      }
      verifyNever(() => profile.updateName(any(), any()));
    });

    test('fails when signed out', () async {
      when(() => auth.currentUserId).thenReturn(null);
      expect(
        await ChangeName(auth, profile)('Camille'),
        const Err<void, Failure>(UnauthorizedFailure()),
      );
    });
  });

  group('ChangeIncome', () {
    setUp(() {
      when(
        () =>
            profile.updateIncome(any(), any(), isShown: any(named: 'isShown')),
      ).thenAnswer((_) async => const Ok(null));
    });

    test('saves what the signed-in user earns, and who sees it', () async {
      const income = Money.eur(240000);
      expect(
        (await ChangeIncome(auth, profile)(income, isShown: true)).isOk,
        isTrue,
      );
      verify(() => profile.updateIncome('u1', income, isShown: true)).called(1);
    });

    test('hides an income that is taken back', () async {
      await ChangeIncome(auth, profile)(null, isShown: true);
      verify(() => profile.updateIncome('u1', null, isShown: false)).called(1);
    });

    test('refuses less than nothing, and nobody', () async {
      expect(
        await ChangeIncome(auth, profile)(const Money.eur(-1), isShown: true),
        const Err<void, Failure>(InvalidInputFailure()),
      );
      when(() => auth.currentUserId).thenReturn(null);
      expect(
        await ChangeIncome(auth, profile)(const Money.eur(1), isShown: true),
        const Err<void, Failure>(UnauthorizedFailure()),
      );
      verifyNever(
        () =>
            profile.updateIncome(any(), any(), isShown: any(named: 'isShown')),
      );
    });
  });
}
