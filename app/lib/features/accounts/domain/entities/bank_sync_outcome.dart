/// The result of syncing one bank connection.
enum BankSyncOutcome {
  /// Balances and transactions are up to date.
  ok,

  /// The consent has expired: the user must reconnect.
  expired,

  /// The daily access budget is used up.
  rateLimited,

  /// The bank failed to answer.
  failed,
}
