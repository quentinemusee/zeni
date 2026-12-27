import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/files/data/files_data_providers.dart';
import 'package:zeni/features/files/domain/entities/account_import.dart';
import 'package:zeni/features/files/domain/usecases/match_accounts.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

part 'imports_providers.g.dart';

/// The last import of each account, by the id of the account, from the cache;
/// `null` while the server does not know about imports.
@riverpod
Stream<Map<String, AccountImport>?> lastImports(Ref ref) =>
    ref.watch(importsRepositoryProvider).watchLastImports();

/// Whether [account] can receive files: it is in one of the user's [spaces],
/// and is not a payment card.
bool _receivesFiles(Account account, List<Space> spaces) =>
    !account.isCard && spaces.any((space) => space.id == account.spaceId);

/// Whether the user may bring a file into [accountId].
@riverpod
bool canImport(Ref ref, String accountId) {
  if (ref.watch(lastImportsProvider).value == null) return false;
  final account = ref.watch(shownAccountProvider(accountId));
  final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
  return account != null && _receivesFiles(account, spaces);
}

/// The accounts that [file] may be of, in every space of the user.
@riverpod
Stream<FileMatch> fileMatch(Ref ref, ReadDocument file) async* {
  final match = MatchAccounts(today: ref.watch(clockProvider));
  final transactions = ref
      .watch(transactionsRepositoryProvider)
      .watchTransactions();
  final spaces = ref.watch(spacesProvider.future);
  final accounts = ref.watch(_allAccountsProvider.future);
  final candidates = [
    for (final account in await accounts)
      if (_receivesFiles(account, await spaces)) account,
  ];
  yield* transactions.map(
    (all) => match(file.bytes, accounts: candidates, transactions: all),
  );
}

/// The accounts of every space, from the cache.
@riverpod
Stream<List<Account>> _allAccounts(Ref ref) =>
    ref.watch(accountsRepositoryProvider).watchAccounts();
