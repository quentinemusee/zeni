import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The spaces a personal expense can be shared with.
List<Space> spacesToShareWith(Iterable<Space> spaces) => [
  for (final space in spaces)
    if (!space.isPersonal &&
        space.sharedExpenseMode != SharedExpenseMode.ignore)
      space,
];

/// Whether [transaction] of an account of [accountKind] in [accountSpaceId]
/// can be shared by its holder, whose personal space is [personalSpaceId]:
/// a booked expense or refund of a personal current account, not a
/// transfer, not shared yet.
bool canShare(
  AccountTransaction transaction, {
  required AccountKind accountKind,
  required String accountSpaceId,
  required String personalSpaceId,
}) =>
    accountSpaceId == personalSpaceId &&
    accountKind == AccountKind.checking &&
    !transaction.isPending &&
    !transaction.isTransfer &&
    !transaction.isShared &&
    !transaction.amount.isZero;

/// Whether [shares] divide [amount]: each of its sign (or zero), adding up
/// to it.
bool sharesAddUp(Money amount, Iterable<ExpenseShare> shares) {
  var total = Money.zero(amount.currency);
  for (final share in shares) {
    if (share.amount.currency != amount.currency) return false;
    if (share.amount.cents * amount.cents < 0) return false;
    total += share.amount;
  }
  return total == amount;
}

/// Whether [split] gives each of [members] a whole percentage, adding up
/// to 100, and names nobody else.
bool validSplit(Map<String, int> split, Iterable<String> members) {
  final ids = members.toSet();
  return split.length == ids.length &&
      ids.every(split.containsKey) &&
      split.values.every((percent) => percent >= 0 && percent <= 100) &&
      split.values.fold(0, (sum, percent) => sum + percent) == 100;
}
