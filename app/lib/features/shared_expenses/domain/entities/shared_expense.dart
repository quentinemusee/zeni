import 'package:zeni/core/money/money.dart';

/// What a member owes of a shared expense: negative for a part of an
/// expense, positive for a part of a refund.
typedef ExpenseShare = ({String userId, Money amount});

/// A transaction, or a part of it, shared with the members of a space.
typedef SharedExpense = ({
  String transactionId,
  String spaceId,

  /// The shared part, of the transaction's sign.
  Money amount,

  /// The member whose account paid it.
  String payerId,

  /// Whether it creates debts between members (the space's mode when it
  /// was shared).
  bool balanced,
  List<ExpenseShare> shares,
});

/// A payment between two members that settles debts.
typedef Settlement = ({
  String id,
  String spaceId,
  String fromUser,
  String toUser,
  Money amount,

  /// The transfer it was recognized from; null when recorded by hand.
  String? transactionId,
  DateTime createdAt,
});

/// What a member is owed (positive) or owes (negative) in a space.
typedef MemberBalance = ({String spaceId, String userId, Money net});

/// A transfer on the accounts of the user, of exactly what a debt is worth:
/// it may have paid it. Only they are told of it.
typedef DebtPayment = ({
  String fromUser,
  String toUser,
  Currency currency,
  DateTime on,
});

/// A payment that settles the debts of a space.
typedef SettleTransfer = ({
  String spaceId,
  String fromUser,
  String toUser,
  Money amount,
});
