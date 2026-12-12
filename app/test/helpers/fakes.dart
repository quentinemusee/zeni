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

/// Registers fallback values for `any()` matchers.
void registerFallbacks() {
  registerFallbackValue(AppLanguage.system);
  registerFallbackValue(AccountKind.checking);
  registerFallbackValue(const Money.eur(0));
  registerFallbackValue(const Institution(name: 'x', country: 'FR'));
}
