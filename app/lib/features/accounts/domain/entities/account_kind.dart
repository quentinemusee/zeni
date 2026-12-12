/// What an account is for; decides whether it counts in the budget.
enum AccountKind {
  /// Current account: counts in the budget and the net worth.
  checking,

  /// Savings account (Livret A, LDDS...): net worth only.
  savings,

  /// Investment (life insurance, PEA, securities): net worth only.
  investment;

  /// Whether the balance is money available for the month's budget.
  bool get countsInBudget => this == checking;
}
