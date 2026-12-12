import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';

/// The accounts grouped by kind, in [AccountKind] order, each group sorted
/// by institution then name. Empty groups are left out.
Map<AccountKind, List<Account>> groupAccountsByKind(List<Account> accounts) {
  final groups = {
    for (final kind in AccountKind.values)
      kind: accounts.where((account) => account.kind == kind).toList()
        ..sort(_compare),
  }..removeWhere((_, group) => group.isEmpty);
  return groups;
}

int _compare(Account a, Account b) {
  final byInstitution = (a.institutionName ?? '').toLowerCase().compareTo(
    (b.institutionName ?? '').toLowerCase(),
  );
  if (byInstitution != 0) return byInstitution;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}
