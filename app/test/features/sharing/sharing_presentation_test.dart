import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/join_page.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _space = Space(id: 's1', kind: SpaceKind.shared, name: 'Home');
const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

void main() {
  late MockSharingRepository sharing;
  late MockSpacesRepository spaces;
  late MockAccountsRepository accounts;

  setUpAll(registerFallbacks);

  setUp(() {
    sharing = emptySharingRepository();
    spaces = MockSpacesRepository();
    accounts = MockAccountsRepository();
    when(accounts.refresh).thenAnswer((_) async => const Ok(null));
    when(spaces.refresh).thenAnswer((_) async => const Ok(null));
    when(spaces.watchSpaces).thenAnswer((_) => Stream.value(const [_space]));
    when(() => sharing.watchMembers('s1')).thenAnswer(
      (_) => Stream.value([
        SpaceMember(
          userId: 'u1',
          displayName: 'Léa',
          isOwner: true,
          trustAll: false,
          joinedAt: DateTime(2026),
        ),
        SpaceMember(
          userId: 'u2',
          displayName: 'Sam',
          isOwner: false,
          trustAll: true,
          joinedAt: DateTime(2026, 2),
        ),
      ]),
    );
    when(() => sharing.watchRequests('s1')).thenAnswer(
      (_) => Stream.value([
        SpaceRequest(
          id: 'r1',
          spaceId: 's1',
          kind: SpaceRequestKind.expenseMode,
          payload: const {'mode': 'ignore'},
          status: SpaceRequestStatus.pending,
          createdBy: 'u2',
          createdAt: DateTime(2026, 12, 10),
          votes: const {'u2': true},
        ),
      ]),
    );
    when(() => sharing.respond('r1', accept: true))
        .thenAnswer((_) async => const Ok(null));
  });

  List<Override> overrides() => [
    spacesRepositoryProvider.overrideWithValue(spaces),
    accountsRepositoryProvider.overrideWithValue(accounts),
    currentSpaceProvider.overrideWith((ref) => Stream.value(_space)),
    authUserIdProvider.overrideWith((ref) => Stream.value('u1')),
    transactionsRepositoryProvider.overrideWithValue(
      emptyTransactionsRepository(),
    ),
    budgetsRepositoryProvider.overrideWithValue(emptyBudgetsRepository()),
    provisionsRepositoryProvider.overrideWithValue(emptyProvisionsRepository()),
  ];

  testWidgets('the space shows its members and accepts a request', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 6000);
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const SpacePage(),
      overrides: overrides(),
      sharing: sharing,
    );
    await tester.pumpAndSettle();

    expect(find.text('Léa (you)'), findsOneWidget);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Common expenses: Ignored'), findsOneWidget);
    await tester.tap(find.byTooltip('Accept'));
    await tester.pumpAndSettle();
    verify(() => sharing.respond('r1', accept: true)).called(1);
    verify(() => sharing.refresh('s1')).called(greaterThan(0));
  });

  testWidgets('an invitation joins its space', (tester) async {
    when(() => sharing.previewInvitation(_token)).thenAnswer(
      (_) async => const Ok(
        InvitationPreview(
          spaceId: 's1',
          spaceName: 'Home',
          memberCount: 2,
          isMember: false,
          invitedBy: 'Léa',
        ),
      ),
    );
    when(() => sharing.acceptInvitation(_token))
        .thenAnswer((_) async => const Ok('s1'));
    final router = GoRouter(
      initialLocation: '/invite',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('Home screen')),
        GoRoute(
          path: '/invite',
          builder: (_, _) => const JoinPage(token: _token),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...sharingOverrides(sharing), ...overrides()],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Léa invites you to Home (2 members).'), findsOneWidget);
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    verify(() => sharing.acceptInvitation(_token)).called(1);
    expect(find.text('Home screen'), findsOneWidget);
  });

  testWidgets('an unknown invitation leads nowhere', (tester) async {
    await tester.pumpApp(
      const JoinPage(token: 'nothing'),
      overrides: overrides(),
      sharing: sharing,
    );
    await tester.pumpAndSettle();
    expect(find.text('This invitation is unknown or expired.'), findsOneWidget);
  });
}
