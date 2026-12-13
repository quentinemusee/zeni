/// What the other members of a shared space see of a personal account;
/// hidden (the default) is the absence of a level.
enum AccountVisibility {
  /// Its name, bank and balance.
  balance,

  /// Everything, its transactions included.
  full,
}

/// An account and a shared space it is shown in.
typedef AccountVisibilityKey = ({String accountId, String spaceId});

/// Whether a space whose id is [spaceId] shows the account [accountId] of
/// the space [accountSpaceId]: its own accounts, and the personal accounts
/// made visible there; with [details], only those whose transactions show.
bool accountShownIn({
  required String accountId,
  required String accountSpaceId,
  required String spaceId,
  required Map<AccountVisibilityKey, AccountVisibility> visibilities,
  bool details = false,
}) {
  if (accountSpaceId == spaceId) return true;
  final level = visibilities[(accountId: accountId, spaceId: spaceId)];
  return level != null && (!details || level == AccountVisibility.full);
}
