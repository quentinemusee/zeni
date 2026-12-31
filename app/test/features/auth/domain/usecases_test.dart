import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/domain/usecases/change_income.dart';
import 'package:zeni/features/auth/domain/usecases/change_language.dart';
import 'package:zeni/features/auth/domain/usecases/change_name.dart';
import 'package:zeni/features/auth/domain/usecases/email_sign_in.dart';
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

  group('an account with a password', () {
    const address = 'lea@example.org';
    const password = 'correct horse';
    const done = Ok<void, Failure>(null);
    const invalid = Err<void, Failure>(InvalidInputFailure());
    const weak = Err<void, Failure>(WeakPasswordFailure());

    test('is opened by its address and its password as typed', () async {
      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async => done);
      final signIn = SignInWithEmail(auth);
      expect(await signIn(email: ' $address ', password: ' a '), done);
      verify(() => auth.signInWithPassword(email: address, password: ' a '))
          .called(1);
      expect(await signIn(email: 'lea', password: password), invalid);
      expect(await signIn(email: address, password: ''), invalid);
      verifyNoMoreInteractions(auth);
    });

    test('is created with a name that holds, and without a password', () async {
      when(
        () => auth.signUp(
          email: any(named: 'email'),
          name: any(named: 'name'),
        ),
      ).thenAnswer((_) async => done);
      final create = CreateAccount(auth);
      expect(await create(email: ' $address', name: ' Léa '), done);
      verify(() => auth.signUp(email: address, name: 'Léa')).called(1);
      expect(await create(email: 'lea', name: 'Léa'), invalid);
      for (final name in [' ', 'a' * (ChangeName.maxLength + 1)]) {
        expect(await create(email: address, name: name), invalid);
      }
      verifyNoMoreInteractions(auth);
    });

    test('has its mails sent to an address', () async {
      when(() => auth.sendPasswordReset(any())).thenAnswer((_) async => done);
      expect(await AskPasswordReset(auth)(' $address '), done);
      verify(() => auth.sendPasswordReset(address)).called(1);
      expect(await AskPasswordReset(auth)('lea'), invalid);
      verifyNoMoreInteractions(auth);
    });

    test('is opened by a link, unless someone is signed in', () async {
      when(() => auth.openLink(any())).thenAnswer((_) async => done);
      expect(
        await OpenAuthLink(auth)('code'),
        const Err<void, Failure>(AlreadySignedInFailure()),
      );
      verifyNever(() => auth.openLink(any()));

      when(() => auth.currentUserId).thenReturn(null);
      expect(await OpenAuthLink(auth)('code'), done);
      verify(() => auth.openLink('code')).called(1);
      for (final code in [null, '']) {
        expect(
          await OpenAuthLink(auth)(code),
          const Err<void, Failure>(LinkExpiredFailure()),
        );
      }
    });

    test(
      'is opened by the code of a mail, unless someone is signed in',
      () async {
        registerFallbackValue(AuthLink.confirm);
        when(
          () => auth.openCode(
            email: any(named: 'email'),
            code: any(named: 'code'),
            link: any(named: 'link'),
          ),
        ).thenAnswer((_) async => done);
        final open = OpenMailCode(auth);
        expect(
          await open(email: address, code: '123456', link: AuthLink.confirm),
          const Err<void, Failure>(AlreadySignedInFailure()),
        );

        when(() => auth.currentUserId).thenReturn(null);
        expect(
          await open(
            email: ' $address ',
            code: ' 123 456 ',
            link: AuthLink.reset,
          ),
          done,
        );
        verify(
          () => auth.openCode(
            email: address,
            code: '123456',
            link: AuthLink.reset,
          ),
        ).called(1);
        expect(
          await open(email: 'lea', code: '123456', link: AuthLink.reset),
          invalid,
        );
        expect(
          await open(email: address, code: '12a456', link: AuthLink.reset),
          const Err<void, Failure>(WrongCodeFailure()),
        );
        verifyNever(
          () => auth.openCode(
            email: any(named: 'email'),
            code: any(named: 'code'),
            link: AuthLink.confirm,
          ),
        );
      },
    );

    test('takes a new password after a link', () async {
      when(() => auth.setPassword(any())).thenAnswer((_) async => done);
      expect(await ChoosePassword(auth)(password), done);
      verify(() => auth.setPassword(password)).called(1);
      expect(await ChoosePassword(auth)('short'), weak);
      verifyNoMoreInteractions(auth);
    });

    test('changes its password for another one', () async {
      when(
        () => auth.changePassword(
          current: any(named: 'current'),
          next: any(named: 'next'),
        ),
      ).thenAnswer((_) async => done);
      final change = ChangePassword(auth);
      expect(await change(current: 'old', next: password), done);
      verify(() => auth.changePassword(current: 'old', next: password))
          .called(1);
      expect(
        await change(current: '', next: password),
        const Err<void, Failure>(WrongCredentialsFailure()),
      );
      expect(await change(current: 'old', next: 'short'), weak);
      expect(await change(current: password, next: password), weak);
      verifyNoMoreInteractions(auth);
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
