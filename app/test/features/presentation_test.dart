import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';
import 'package:zeni/features/auth/presentation/sign_in_page.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/settings/presentation/settings_page.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/home_page.dart';

import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

import '../helpers/fakes.dart';
import '../helpers/pump_app.dart';

void main() {
  late MockAuthRepository auth;
  late MockProfileRepository profile;
  late MockSpacesRepository spaces;

  setUpAll(registerFallbacks);

  setUp(() {
    auth = MockAuthRepository();
    profile = MockProfileRepository();
    spaces = MockSpacesRepository();
    when(() => auth.currentUserId).thenReturn('u1');
    when(auth.watchUserId).thenAnswer((_) => Stream.value('u1'));
    when(() => profile.watchProfile('u1')).thenAnswer(
      (_) => Stream.value(
        const UserProfile(
          id: 'u1',
          displayName: 'Léa Martin',
          language: AppLanguage.french,
        ),
      ),
    );
    when(() => profile.refresh(any())).thenAnswer((_) async => const Ok(null));
    when(spaces.refresh).thenAnswer((_) async => const Ok(null));
    when(spaces.watchSpaces).thenAnswer(
      (_) => Stream.value(const [Space(id: 's1', kind: SpaceKind.personal)]),
    );
  });

  List<Override> overrides() => [
    authRepositoryProvider.overrideWithValue(auth),
    profileRepositoryProvider.overrideWithValue(profile),
    spacesRepositoryProvider.overrideWithValue(spaces),
    transactionsRepositoryProvider.overrideWithValue(
      emptyTransactionsRepository(),
    ),
    budgetsRepositoryProvider.overrideWithValue(emptyBudgetsRepository()),
    provisionsRepositoryProvider.overrideWithValue(emptyProvisionsRepository()),
  ];

  group('SignInPage', () {
    testWidgets('signs in with Google', (tester) async {
      when(auth.signInWithGoogle).thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const SignInPage(), overrides: overrides());

      expect(find.text('Zeni'), findsOneWidget);
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      verify(auth.signInWithGoogle).called(1);
      verify(() => profile.refresh('u1')).called(1);
    });

    testWidgets('shows a translated error', (tester) async {
      when(auth.signInWithGoogle)
          .thenAnswer((_) async => const Err(CancelledFailure()));
      await tester.pumpApp(
        const SignInPage(),
        overrides: overrides(),
        locale: const Locale('fr'),
      );

      await tester.tap(find.text('Continuer avec Google'));
      await tester.pumpAndSettle();

      expect(find.text('Connexion annulée.'), findsOneWidget);
    });
  });

  group('HomePage', () {
    testWidgets('greets the user in their personal space', (tester) async {
      await tester.pumpApp(const HomePage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(find.text('Personal'), findsOneWidget);
      expect(find.text('Hello Léa'), findsOneWidget);
      verify(spaces.refresh).called(1);
    });

    testWidgets('offers to retry a failed sync', (tester) async {
      when(spaces.refresh).thenAnswer((_) async => const Err(NetworkFailure()));
      await tester.pumpApp(const HomePage(), overrides: overrides());
      await tester.pumpAndSettle();

      expect(
        find.text('No connection. Check your network and try again.'),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
    });
  });

  group('SettingsPage', () {
    testWidgets('changes the language', (tester) async {
      when(() => profile.updateLanguage(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const SettingsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      verify(() => profile.updateLanguage('u1', AppLanguage.english)).called(1);
    });

    testWidgets('signs out', (tester) async {
      when(auth.signOut).thenAnswer((_) async => const Ok(null));
      await tester.pumpApp(const SettingsPage(), overrides: overrides());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      verify(auth.signOut).called(1);
    });
  });
}
