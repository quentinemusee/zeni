/// A member's bank connection feeding a common account, besides the
/// account's own connection.
typedef AccountSource = ({String accountId, String ownerId});

/// Whether the user's bank feeds the account [accountId]: through its own
/// connection [connectionId], one of [ownConnections], or as one of its
/// [sources].
bool feedsAccount({
  required String accountId,
  required String? connectionId,
  required Set<String> ownConnections,
  required List<AccountSource> sources,
  required String userId,
}) =>
    (connectionId != null && ownConnections.contains(connectionId)) ||
    sources.any((s) => s.accountId == accountId && s.ownerId == userId);

/// How many members' banks feed the bank account [accountId].
int feederCount(String accountId, List<AccountSource> sources) =>
    1 + sources.where((s) => s.accountId == accountId).length;

/// Whether the bank account [accountId] is fed by its own connection only.
bool hasOneSource(String accountId, List<AccountSource> sources) =>
    feederCount(accountId, sources) == 1;
