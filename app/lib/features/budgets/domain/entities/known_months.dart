import 'dart:math';

import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The budget month each account is known from, by account id: the one of
/// the oldest of its [transactions], when months start on [startDay].
Map<String, BudgetMonth> firstMonths(
  Iterable<AccountTransaction> transactions, {
  required int startDay,
}) {
  final firsts = <String, BudgetMonth>{};
  for (final transaction in transactions) {
    final its = BudgetMonth.containing(
      transaction.bookedAt,
      startDay: startDay,
    );
    final first = firsts[transaction.accountId];
    if (first == null || its.compareTo(first) < 0) {
      firsts[transaction.accountId] = its;
    }
  }
  return firsts;
}

/// The first month known whole: the one after the latest of the [firsts]
/// months of the accounts in [used], of all of them when none is. `null`
/// when no account is known.
///
/// The bank gives the first month of an account from some day on; and an
/// account added since would make any month before it look cheap.
BudgetMonth? wholeFrom(
  Map<String, BudgetMonth> firsts, [
  Set<String> used = const {},
]) {
  BudgetMonth? latest;
  for (final MapEntry(key: account, value: first) in firsts.entries) {
    if (used.isNotEmpty && !used.contains(account)) continue;
    if (latest == null || first.compareTo(latest) > 0) latest = first;
  }
  return latest?.next;
}

/// The accounts among those that [spent], in cents over [months] months, that
/// the months before must have known too.
///
/// The smallest ones are left out as long as, together, they weigh less than
/// a difference worth telling ([leastDifference]): a new account that pays
/// for a coffee does not make the older months look cheap.
Set<String> accountsThatWeigh(Map<String, int> spent, {int months = 1}) {
  final total = spent.values.fold(0, (sum, cents) => sum + cents);
  final least = leastDifference((total / months).round());
  final smallest = spent.keys.toList()
    ..sort((a, b) {
      final bySize = spent[a]!.abs().compareTo(spent[b]!.abs());
      return bySize != 0 ? bySize : a.compareTo(b);
    });
  final weigh = spent.keys.toSet();
  var left = 0;
  // The largest always counts: without it nothing would be compared.
  for (final account in smallest.take(max(0, smallest.length - 1))) {
    left += spent[account]!.abs();
    if (left >= least * months) break;
    weigh.remove(account);
  }
  return weigh;
}

/// The difference worth telling, in cents, where a month is worth [usual]:
/// 2 % of it, or 5 €.
int leastDifference(int usual) => max(500, (usual.abs() * 0.02).round());
