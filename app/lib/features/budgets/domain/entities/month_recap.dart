import 'dart:math';

import 'package:meta/meta.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// What a month spent in a category, against the months before.
@immutable
final class CategoryChange {
  /// Creates a change.
  const new({
    required this.categoryId,
    required this.cents,
    required this.usual,
  });

  /// The category.
  final String categoryId;

  /// What was spent, refunds deducted, in cents.
  final int cents;

  /// What the months before spent on average, in cents.
  final int usual;

  /// How much more was spent, in cents; negative for less.
  int get difference => cents - usual;
}

/// How a budget month went, against the ones before it: the story its totals
/// do not tell.
///
/// The totals themselves come from the server; what is here only shows and
/// decides nothing.
@immutable
final class MonthRecap {
  /// Creates a recap.
  const new({
    required this.month,
    this.references = const [],
    this.cents = 0,
    this.usual = 0,
    this.usualByCategory = const {},
    this.changes = const [],
    this.unusual = const [],
  });

  /// Tells how [month] went from the [transactions] of its space, where each
  /// adds to the categories what [spentByCategory] says, in cents.
  ///
  /// The [parents] are the main categories of the subcategories: one counts
  /// what its subcategories spend, as on its page. The operations still in
  /// [uncategorized] count in the total, but say nothing about what the
  /// money was for.
  factory of(
    Iterable<AccountTransaction> transactions, {
    required BudgetMonth month,
    required int startDay,
    required Map<String, int> Function(AccountTransaction transaction)
    spentByCategory,
    Map<String, String> parents = const {},
    String? uncategorized,
  }) {
    final firsts = <String, BudgetMonth>{};
    final expenses = <BudgetMonth, List<_Expense>>{};
    for (final transaction in transactions) {
      final its = BudgetMonth.containing(
        transaction.bookedAt,
        startDay: startDay,
      );
      final first = firsts[transaction.accountId] ??= its;
      if (its.compareTo(first) < 0) firsts[transaction.accountId] = its;
      final age = month.monthsAfter(its);
      if (age < 0 || age > _compared) continue;
      final parts = spentByCategory(transaction);
      if (parts.isEmpty) continue;
      (expenses[its] ??= []).add(_Expense(transaction, parts));
    }

    final own = expenses[month] ?? const [];
    final cents = own.fold(0, (sum, expense) => sum + expense.cents);
    final references = _references(month, firsts, {
      for (final expense in own) expense.transaction.accountId,
    });
    if (references.isEmpty) return MonthRecap(month: month, cents: cents);

    final others = [for (final before in references) ...?expenses[before]];
    int average(int total) => (total / references.length).round();
    final usual = average(others.fold(0, (sum, e) => sum + e.cents));
    final now = _byCategory(own, parents);
    final before = _byCategory(
      others,
      parents,
    ).map((id, total) => MapEntry(id, average(total)));
    // A main category with expenses of its own stands for the whole family.
    final sorted = {
      for (final expense in [...own, ...others]) ...expense.parts.keys,
    };
    final changes = [
      for (final id in sorted)
        if (id != uncategorized && !sorted.contains(parents[id]))
          CategoryChange(
            categoryId: id,
            cents: now[id] ?? 0,
            usual: before[id] ?? 0,
          ),
    ];
    final least = _least(usual);
    return MonthRecap(
      month: month,
      references: references,
      cents: cents,
      usual: usual,
      usualByCategory: before,
      changes: [
        ...(changes
              ..removeWhere((change) => change.difference.abs() < least)
              ..sort((a, b) {
                final bySize = b.difference.abs().compareTo(a.difference.abs());
                return bySize != 0
                    ? bySize
                    : a.categoryId.compareTo(b.categoryId);
              }))
            .take(_changesShown),
      ],
      unusual: _unusualAmong(own, others, usual),
    );
  }

  /// How many months a month is compared with.
  static const _compared = 3;

  /// How many changes are worth telling.
  static const _changesShown = 5;

  /// How many unusual expenses are worth telling.
  static const _unusualShown = 3;

  /// The month.
  final BudgetMonth month;

  /// The months it is compared with, the latest first; none when the history
  /// is too short.
  final List<BudgetMonth> references;

  /// What was spent, refunds deducted, in cents. The shares of the yearly
  /// expenses, the same every month, are not part of it.
  final int cents;

  /// What the [references] spent on average, in cents, by the same rules.
  final int usual;

  /// The same in each category where they spent something, its subcategories
  /// included.
  final Map<String, int> usualByCategory;

  /// The categories that moved, the largest differences first.
  final List<CategoryChange> changes;

  /// The expenses unlike any other of their category, the largest first.
  final List<AccountTransaction> unusual;

  /// How much more was spent than usual, in cents: negative for less, zero
  /// when the difference is not worth telling.
  int get difference {
    final difference = cents - usual;
    return references.isEmpty || difference.abs() < _least(usual)
        ? 0
        : difference;
  }

  /// The months before [month] that say what one costs: those that every
  /// account in [used] had whole, when [firsts] are the first months the
  /// accounts are known from. The bank gives that one from some day on; and
  /// an account added since would make any month look expensive.
  static List<BudgetMonth> _references(
    BudgetMonth month,
    Map<String, BudgetMonth> firsts,
    Set<String> used,
  ) => [
    if (firsts.isNotEmpty)
      for (
        var before = month.previous;
        month.monthsAfter(before) <= _compared &&
            firsts.entries.every(
              (first) =>
                  used.isNotEmpty && !used.contains(first.key) ||
                  before.compareTo(first.value) > 0,
            );
        before = before.previous
      )
        before,
  ];

  /// The difference worth telling, in cents, where a month costs [usual]:
  /// 2 % of it, or 5 €.
  static int _least(int usual) => max(500, (usual * 0.02).round());

  /// The [own] expenses at least twice as large as any of the [others] in
  /// the same categories, that weigh something in a [usual] month: 5 % of
  /// it, or 20 €.
  static List<AccountTransaction> _unusualAmong(
    List<_Expense> own,
    List<_Expense> others,
    int usual,
  ) {
    final least = max(2000, (usual * 0.05).round());
    final largest = <String, int>{};
    for (final expense in others) {
      for (final id in expense.parts.keys) {
        largest[id] = max(largest[id] ?? 0, expense.cents);
      }
    }
    final unusual =
        [
          for (final expense in own)
            if (expense.cents >= least &&
                expense.parts.keys.every(
                  (id) => expense.cents >= 2 * (largest[id] ?? 0),
                ))
              expense,
        ]..sort((a, b) {
          final bySize = b.cents.compareTo(a.cents);
          return bySize != 0
              ? bySize
              : a.transaction.id.compareTo(b.transaction.id);
        });
    return [
      for (final expense in unusual.take(_unusualShown)) expense.transaction,
    ];
  }

  /// What the [expenses] add to each category and to its main one, in cents.
  static Map<String, int> _byCategory(
    List<_Expense> expenses,
    Map<String, String> parents,
  ) {
    final totals = <String, int>{};
    for (final expense in expenses) {
      for (final MapEntry(key: id, value: cents) in expense.parts.entries) {
        for (final category in [id, ?parents[id]]) {
          totals[category] = (totals[category] ?? 0) + cents;
        }
      }
    }
    return totals;
  }
}

/// A transaction and what it adds to each category.
final class _Expense {
  new(this.transaction, this.parts)
    : cents = parts.values.fold(0, (sum, cents) => sum + cents);

  final AccountTransaction transaction;
  final Map<String, int> parts;
  final int cents;
}
