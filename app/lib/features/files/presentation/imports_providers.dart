import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/files/data/files_data_providers.dart';
import 'package:zeni/features/files/domain/entities/account_import.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'imports_providers.g.dart';

/// The last import of each account, by the id of the account, from the cache;
/// `null` while the server does not know about imports.
@riverpod
Stream<Map<String, AccountImport>?> lastImports(Ref ref) =>
    ref.watch(importsRepositoryProvider).watchLastImports();

/// Whether the user may bring a file into [accountId]: an account of one of
/// their spaces, which cards are not.
@riverpod
bool canImport(Ref ref, String accountId) {
  if (ref.watch(lastImportsProvider).value == null) return false;
  final account = ref.watch(shownAccountProvider(accountId));
  final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
  return account != null &&
      !account.isCard &&
      spaces.any((space) => space.id == account.spaceId);
}
