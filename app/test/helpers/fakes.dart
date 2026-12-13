import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/repositories/accounts_repository.dart';
import 'package:zeni/features/accounts/domain/repositories/bank_link_repository.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/repositories/auth_repository.dart';
import 'package:zeni/features/auth/domain/repositories/profile_repository.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

class MockAuthRepository extends Mock implements AuthRepository;

class MockProfileRepository extends Mock implements ProfileRepository;

class MockSpacesRepository extends Mock implements SpacesRepository;

class MockAccountsRepository extends Mock implements AccountsRepository;

class MockBankLinkRepository extends Mock implements BankLinkRepository;

class MockTransactionsRepository extends Mock implements TransactionsRepository;

/// A transactions repository with no data.
MockTransactionsRepository emptyTransactionsRepository() {
  final repository = MockTransactionsRepository();
  when(repository.watchTransactions).thenAnswer((_) => Stream.value(const []));
  when(repository.watchCategories).thenAnswer((_) => Stream.value(const []));
  when(repository.watchRules).thenAnswer((_) => Stream.value(const []));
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
