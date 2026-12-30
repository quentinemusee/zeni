import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:mocktail/mocktail.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/core/supabase/live_changes.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/contributions/data/contributions_data_providers.dart';
import 'package:zeni/features/contributions/domain/repositories/contributions_repository.dart';
import 'package:zeni/features/files/data/files_data_providers.dart';
import 'package:zeni/features/files/domain/repositories/imports_repository.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';
import 'package:zeni/features/late_changes/data/late_changes_remote_data_source.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/notifications/domain/repositories/notifications_repository.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';
import 'package:zeni/features/shared_expenses/data/shared_expenses_data_providers.dart';
import 'package:zeni/features/shared_expenses/domain/repositories/shared_expenses_repository.dart';
import 'package:zeni/features/sharing/data/sharing_data_providers.dart';
import 'package:zeni/features/sharing/domain/repositories/sharing_repository.dart';
import 'package:zeni/features/spaces/data/selected_space_store.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

import '../features/late_changes/domain/changes.dart';
import '../support/fake_platform.dart';

class MockAuthRepository extends Mock implements AuthRepository;

class MockProfileRepository extends Mock implements ProfileRepository;

class MockSpacesRepository extends Mock implements SpacesRepository;

class MockAccountsRepository extends Mock implements AccountsRepository;

class MockBankLinkRepository extends Mock implements BankLinkRepository;

class MockTransactionsRepository extends Mock implements TransactionsRepository;

/// Forgets when the last sync was, for the pages tested without a cache.
class FakeLastSync implements LastSyncStore {
  @override
  Stream<DateTime?> watch([Synced synced = .everything]) => Stream.value(null);

  @override
  Future<void> write(DateTime at, [Synced synced = .everything]) async {}
}

/// The session and the profile of `u1`, which sync without a change.
List<Override> signedInOverrides() {
  final auth = MockAuthRepository();
  final profile = MockProfileRepository();
  when(() => auth.currentUserId).thenReturn('u1');
  when(() => profile.watchProfile('u1')).thenAnswer((_) => Stream.value(null));
  when(() => profile.refresh(any())).thenAnswer((_) async => const Ok(null));
  return [
    authRepositoryProvider.overrideWithValue(auth),
    profileRepositoryProvider.overrideWithValue(profile),
  ];
}

/// A transactions repository with no data.
MockTransactionsRepository emptyTransactionsRepository() {
  final repository = MockTransactionsRepository();
  when(repository.watchTransactions).thenAnswer((_) => Stream.value(const []));
  when(repository.watchCategories).thenAnswer((_) => Stream.value(const []));
  when(repository.watchRules).thenAnswer((_) => Stream.value(const []));
  when(repository.watchParts).thenAnswer((_) => Stream.value(const {}));
  when(repository.refresh).thenAnswer((_) async => const Ok(null));
  return repository;
}

class MockBudgetsRepository extends Mock implements BudgetsRepository;

/// A budgets repository with no budget: every month is empty.
MockBudgetsRepository emptyBudgetsRepository() {
  final repository = MockBudgetsRepository();
  when(() => repository.watchOverview(any(), any()))
      .thenAnswer((_) => Stream.value(null));
  when(() => repository.refresh(any(), any()))
      .thenAnswer((_) async => const Ok(null));
  when(
    () => repository.watchSummaries(
      any(),
      until: any(named: 'until'),
      months: any(named: 'months'),
    ),
  ).thenAnswer((_) => Stream.value(const {}));
  when(
    () => repository.refreshSummaries(
      any(),
      until: any(named: 'until'),
      months: any(named: 'months'),
    ),
  ).thenAnswer((_) async => const Ok(null));
  return repository;
}

class MockProvisionsRepository extends Mock implements ProvisionsRepository;

/// A provisions repository with nothing: no provision, no series, no header.
MockProvisionsRepository emptyProvisionsRepository() {
  final repository = MockProvisionsRepository();
  when(() => repository.watchProvisions(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchRecurring(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchHeader(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchLinks(any()))
      .thenAnswer((_) => Stream.value(const {}));
  when(() => repository.refresh(any(), any()))
      .thenAnswer((_) async => const Ok(null));
  return repository;
}

/// Registers fallback values for `any()` matchers.
void registerFallbacks() {
  registerFallbackValue(AppLanguage.system);
  registerFallbackValue(AccountKind.checking);
  registerFallbackValue(const Money.eur(0));
  registerFallbackValue(const Institution(name: 'x', country: 'FR'));
  registerFallbackValue(BudgetMonth(2026, 1));
  registerFallbackValue(DateTime(2026));
}

class MockSharingRepository extends Mock implements SharingRepository;

/// A sharing repository with no member, request or visibility.
MockSharingRepository emptySharingRepository() {
  final repository = MockSharingRepository();
  when(() => repository.watchMembers(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchRequests(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(repository.watchVisibilities).thenAnswer((_) => Stream.value(const {}));
  when(repository.watchAccountSources)
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.refresh(any())).thenAnswer((_) async => const Ok(null));
  return repository;
}

class MockSharedExpensesRepository extends Mock
    implements SharedExpensesRepository;

/// A shared expenses repository with no expense, balance or settlement.
MockSharedExpensesRepository emptySharedExpensesRepository() {
  final repository = MockSharedExpensesRepository();
  when(repository.watchExpenses).thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchSettlements(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchBalances(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchPlan(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.watchPayments(any()))
      .thenAnswer((_) => Stream.value(const []));
  when(() => repository.refresh(any())).thenAnswer((_) async => const Ok(null));
  return repository;
}

class MockContributionsRepository extends Mock
    implements ContributionsRepository;

/// A contributions repository of a server that does not know about them.
MockContributionsRepository emptyContributionsRepository() {
  registerFallbackValue(BudgetMonth(2026, 1));
  final repository = MockContributionsRepository();
  when(() => repository.watch(any())).thenAnswer((_) => Stream.value(null));
  when(() => repository.refresh(any(), any()))
      .thenAnswer((_) async => const Ok(null));
  return repository;
}

class MockImportsRepository extends Mock implements ImportsRepository;

/// An imports repository of a server that does not know about them.
MockImportsRepository emptyImportsRepository() {
  final repository = MockImportsRepository();
  when(repository.watchLastImports).thenAnswer((_) => Stream.value(null));
  when(repository.refresh).thenAnswer((_) async => const Ok(null));
  return repository;
}

class MockNotificationsRepository extends Mock
    implements NotificationsRepository;

/// A notifications repository that told nothing yet, nor the settings.
MockNotificationsRepository emptyNotificationsRepository() {
  final repository = MockNotificationsRepository();
  when(repository.watchInbox).thenAnswer((_) => Stream.value(const []));
  when(repository.watchSettings).thenAnswer((_) => Stream.value(null));
  when(repository.refresh).thenAnswer((_) async => const Ok(null));
  return repository;
}

/// Remembers nothing.
class FakeSelectedSpaceStore implements SelectedSpaceStore {
  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String spaceId) async {}
}

/// The user `u1` and their sharing without a server: no member, request,
/// visibility, change, contribution, import or notification.
List<Override> sharingOverrides([
  SharingRepository? sharing,
  SharedExpensesRepository? sharedExpenses,
]) => [
  authUserIdProvider.overrideWithBuild((_, _) => 'u1'),
  networkProvider.overrideWithValue(FakeNetwork()),
  pushesProvider.overrideWithValue(
    FakePushes()..current = PushStatus.unavailable,
  ),
  lastSyncStoreProvider.overrideWithValue(FakeLastSync()),
  sharingRepositoryProvider.overrideWithValue(
    sharing ?? emptySharingRepository(),
  ),
  sharedExpensesRepositoryProvider.overrideWithValue(
    sharedExpenses ?? emptySharedExpensesRepository(),
  ),
  savedSharedExpensesRepositoryProvider.overrideWithValue(
    sharedExpenses ?? emptySharedExpensesRepository(),
  ),
  contributionsRepositoryProvider.overrideWithValue(
    emptyContributionsRepository(),
  ),
  importsRepositoryProvider.overrideWithValue(emptyImportsRepository()),
  notificationsRepositoryProvider.overrideWithValue(
    emptyNotificationsRepository(),
  ),
  liveChangesProvider.overrideWithValue(FakeRealtime()),
  selectedSpaceStoreProvider.overrideWithValue(FakeSelectedSpaceStore()),
  // A server that takes nothing late: every change is asked as ever.
  waitingFileProvider.overrideWithValue(WaitingInMemory()),
  waitingChangesRepositoryProvider.overrideWithValue(
    MemoryChanges()..known = {},
  ),
  lateChangesRemoteProvider.overrideWithValue(_NothingLate()),
];

class _NothingLate implements LateChangesRemoteDataSource {
  @override
  Future<List<String>> offlineKinds() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Nothing waits: nothing is sent.');
}
