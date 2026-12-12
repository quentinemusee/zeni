import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/usecases/change_language.dart';
import 'package:zeni/features/auth/domain/usecases/sign_in_with_google.dart';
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

  group('SignInWithGoogle', () {
    test('signs in then syncs', () async {
      when(() => auth.signInWithGoogle())
          .thenAnswer((_) async => const Ok(null));
      final result = await SignInWithGoogle(auth, sync)();
      expect(result.isOk, isTrue);
      verify(() => profile.refresh('u1')).called(1);
    });

    test('succeeds even if the first sync fails', () async {
      when(() => auth.signInWithGoogle())
          .thenAnswer((_) async => const Ok(null));
      when(() => spaces.refresh())
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect((await SignInWithGoogle(auth, sync)()).isOk, isTrue);
    });

    test('stops on a sign-in failure', () async {
      when(() => auth.signInWithGoogle())
          .thenAnswer((_) async => const Err(CancelledFailure()));
      expect(
        await SignInWithGoogle(auth, sync)(),
        const Err<void, Failure>(CancelledFailure()),
      );
      verifyNever(() => profile.refresh(any()));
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
}
