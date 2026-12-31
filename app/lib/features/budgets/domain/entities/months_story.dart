import 'dart:math';

import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/known_months.dart';
import 'package:zeni/features/budgets/domain/entities/month_recap.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// What the months are compared on.
enum MonthsSubject {
  /// What went out.
  spent,

  /// What came in.
  income,

  /// What was put aside.
  saved,
}

/// The figures of a budget month, in cents: those of the server.
@immutable
final class MonthFigures {
  /// Creates the figures of [month].
  const new({
    required this.month,
    this.income = 0,
    this.spent = 0,
    this.saved = 0,
    this.whole = false,
  });

  /// The month.
  final BudgetMonth month;

  /// What came in.
  final int income;

  /// What went out.
  final int spent;

  /// What was put aside.
  final int saved;

  /// Whether it is over and known from its first day: only such a month
  /// counts in an average.
  final bool whole;

  /// What is left of the income.
  int get left => income - spent;

  /// Its figure for [subject].
  int of(MonthsSubject subject) => switch (subject) {
    MonthsSubject.spent => spent,
    MonthsSubject.income => income,
    MonthsSubject.saved => saved,
  };
}

/// What the last three months are compared with.
enum TrendBase {
  /// The same three months, a year earlier.
  yearAgo,

  /// The three months before them.
  monthsBefore,
}

/// Where a figure goes: the average of the last three months against an
/// average of three older ones.
@immutable
final class MonthsTrend {
  /// Creates a trend.
  const new({required this.base, required this.cents, required this.before});

  /// What the last three months are compared with.
  final TrendBase base;

  /// The average of the last three months, in cents.
  final int cents;

  /// The average of the older ones, in cents.
  final int before;

  /// How much more a month is worth now, in cents: negative for less, zero
  /// when the difference is not worth telling.
  int get difference {
    final difference = cents - before;
    return difference.abs() < leastDifference(before) ? 0 : difference;
  }
}

/// What a category weighs in a usual month.
@immutable
final class CategoryShare {
  /// Creates a share.
  const new({
    required this.categoryId,
    required this.cents,
    required this.percent,
  });

  /// The main category.
  final String categoryId;

  /// What it costs a month on average, in cents.
  final int cents;

  /// Its part of the spending, in whole percents.
  final int percent;
}

/// The months side by side: what one is worth, and where it goes.
///
/// The figures of each month come from the server; the averages and what
/// the categories did only show and decide nothing.
@immutable
final class MonthsStory {
  /// Creates a story.
  const new({
    required this.currency,
    required this.months,
    this.knownSince,
    this.waitsFor,
    this.base,
    this.changes = const [],
    this.shares = const [],
  });

  /// Tells the months up to the [current] one from their [summaries], the
  /// figures of the server in one currency, and from the [transactions] of
  /// the space in that currency, where each adds to the categories what
  /// [spentByCategory] says, in cents.
  ///
  /// The [parents] are the main categories of the subcategories: only main
  /// ones are told, with what their subcategories spend. The operations
  /// still in [uncategorized] count in the spending, but say nothing about
  /// what the money was for.
  factory of({
    required Map<BudgetMonth, MonthSummary> summaries,
    required Iterable<AccountTransaction> transactions,
    required BudgetMonth current,
    required int startDay,
    required Currency currency,
    required Map<String, int> Function(AccountTransaction transaction)
    spentByCategory,
    Map<String, String> parents = const {},
    String? uncategorized,
  }) {
    final firsts = firstMonths(transactions, startDay: startDay);
    final expenses = <BudgetMonth, List<Map<String, int>>>{};
    // The accounts that the last three months over are made of: the months
    // before must have them whole, as for the recap of a month.
    final spent = <String, int>{};
    for (final transaction in transactions) {
      final its = BudgetMonth.containing(
        transaction.bookedAt,
        startDay: startDay,
      );
      final age = current.monthsAfter(its);
      if (age < 0 || age > shown) continue;
      final parts = spentByCategory(transaction);
      if (parts.isEmpty) continue;
      (expenses[its] ??= []).add(parts);
      if (age > 0 && age <= _compared) {
        final account = transaction.accountId;
        spent[account] = parts.values.fold(
          spent[account] ?? 0,
          (sum, cents) => sum + cents,
        );
      }
    }

    final used = accountsThatWeigh(spent, months: _compared);
    final from = wholeFrom(firsts, used);
    final oldest = firsts.values.fold(
      current,
      (oldest, first) => first.compareTo(oldest) < 0 ? first : oldest,
    );
    final months = [
      for (
        var month = current;
        current.monthsAfter(month) <= shown && month.compareTo(oldest) >= 0;
        month = month.previous
      )
        MonthFigures(
          month: month,
          income: summaries[month]?.income.cents ?? 0,
          spent: summaries[month]?.spent.cents ?? 0,
          saved: summaries[month]?.saved.cents ?? 0,
          whole: month != current && from != null && month.compareTo(from) >= 0,
        ),
    ].reversed.toList();

    final story = MonthsStory(
      currency: currency,
      months: months,
      knownSince: from?.previous,
      waitsFor: _newest(firsts, used, current),
    );
    final recent = story._recent;
    final base = story._baseOf(recent);

    Map<String, int> totals(Iterable<MonthFigures> months) {
      final totals = <String, int>{};
      for (final figures in months) {
        for (final parts
            in expenses[figures.month] ?? const <Map<String, int>>[]) {
          for (final MapEntry(key: id, value: cents) in parts.entries) {
            final main = parents[id] ?? id;
            totals[main] = (totals[main] ?? 0) + cents;
          }
        }
      }
      return totals;
    }

    int sum(Map<String, int> totals) =>
        totals.values.fold(0, (sum, cents) => sum + cents);

    final now = totals(recent);
    final before = base == null
        ? const <String, int>{}
        : totals(story._reference(recent, base));
    final least = leastDifference((sum(before) / _compared).round());
    final changes = [
      if (base != null)
        for (final id in {...now.keys, ...before.keys})
          if (id != uncategorized)
            CategoryChange(
              categoryId: id,
              cents: ((now[id] ?? 0) / _compared).round(),
              usual: ((before[id] ?? 0) / _compared).round(),
            ),
    ];

    final period = story.period;
    final usual = totals(period);
    final all = sum(usual);
    final shares = [
      for (final MapEntry(key: id, value: cents) in usual.entries)
        if (id != uncategorized && cents > 0 && all > 0)
          CategoryShare(
            categoryId: id,
            cents: (cents / period.length).round(),
            percent: (100 * cents / all).round(),
          ),
    ];
    return MonthsStory(
      currency: currency,
      months: months,
      knownSince: story.knownSince,
      waitsFor: story.waitsFor,
      base: base,
      changes: [
        ...(changes
              ..removeWhere((change) => change.difference.abs() < least)
              ..sort((a, b) {
                final bySize = b.difference.abs().compareTo(a.difference.abs());
                return bySize != 0
                    ? bySize
                    : a.categoryId.compareTo(b.categoryId);
              }))
            .take(_told),
      ],
      shares: [
        ...(shares..sort((a, b) {
              final bySize = b.cents.compareTo(a.cents);
              return bySize != 0
                  ? bySize
                  : a.categoryId.compareTo(b.categoryId);
            }))
            .take(_told),
      ],
    );
  }

  /// How many months show before the current one.
  static const shown = 24;

  /// How many months the server is asked for: those shown, and the current
  /// one.
  static const int fetched = shown + 1;

  /// How many whole months it takes to tell what one is worth.
  static const enoughMonths = 3;

  /// How many months say what a usual one is worth.
  static const _usual = 12;

  /// How many months tell where the figures go.
  static const _compared = 3;

  /// How many categories are worth telling.
  static const _told = 5;

  /// The currency of the figures.
  final Currency currency;

  /// The months, oldest first: from the first one an account is known in,
  /// two years back at most, to the current one.
  final List<MonthFigures> months;

  /// The month the accounts in use are known from, itself not whole; `null`
  /// when none is known.
  final BudgetMonth? knownSince;

  /// The account added since that keeps the months from being compared, where
  /// the others are known for long enough; `null` when there is none.
  final String? waitsFor;

  /// What the last three months are compared with; `null` when the history
  /// is too short.
  final TrendBase? base;

  /// The main categories that cost more or less on the last three months,
  /// against [base], the largest differences first.
  final List<CategoryChange> changes;

  /// The main categories that weigh the most in a usual month, the heaviest
  /// first.
  final List<CategoryShare> shares;

  /// The months that count: over, and known from their first day.
  List<MonthFigures> get whole => [
    for (final month in months)
      if (month.whole) month,
  ];

  /// Whether there is enough to tell what a month is worth.
  bool get isEnough => whole.length >= enoughMonths;

  /// Whether a year of whole months is not there yet.
  bool get isShort => whole.length < _usual;

  /// The months that say what a usual one is worth: the last twelve whole
  /// ones, or fewer.
  List<MonthFigures> get period {
    final whole = this.whole;
    return whole.sublist(max(0, whole.length - _usual));
  }

  /// What a usual month is worth for [subject], in cents; zero without a
  /// whole month.
  int usual(MonthsSubject subject) =>
      _average(period, (month) => month.of(subject));

  /// What is left of the income in a usual month, in cents: negative when
  /// more goes out than comes in. `null` when nothing came in.
  int? get left {
    final period = this.period;
    return period.any((month) => month.income != 0)
        ? _average(period, (month) => month.left)
        : null;
  }

  /// In how many months of the [period] something was left of the income.
  int get monthsWithLeft => period.where((month) => month.left > 0).length;

  /// Where [subject] goes; `null` when the history is too short to tell.
  MonthsTrend? trend(MonthsSubject subject) {
    final base = this.base;
    if (base == null) return null;
    final recent = _recent;
    int figure(MonthFigures month) => month.of(subject);
    return MonthsTrend(
      base: base,
      cents: _average(recent, figure),
      before: _average(_reference(recent, base), figure),
    );
  }

  /// The last three whole months; fewer when there are not as many.
  List<MonthFigures> get _recent {
    final whole = this.whole;
    return whole.sublist(max(0, whole.length - _compared));
  }

  /// What [recent] can be compared with: the same months a year earlier
  /// when they are whole, else the three before once they are.
  TrendBase? _baseOf(List<MonthFigures> recent) {
    if (recent.length < _compared) return null;
    if (_reference(recent, TrendBase.yearAgo).length == _compared) {
      return TrendBase.yearAgo;
    }
    return whole.length >= 2 * _compared ? TrendBase.monthsBefore : null;
  }

  /// The whole months that [recent] is compared with.
  List<MonthFigures> _reference(List<MonthFigures> recent, TrendBase base) {
    final back = base == TrendBase.yearAgo ? 12 : _compared;
    return [
      for (final month in months)
        if (month.whole &&
            recent.any((one) => one.month.monthsAfter(month.month) == back))
          month,
    ];
  }

  /// The account of [used] known for the shortest, when there are too few
  /// whole months up to the [current] one because of it alone or of others
  /// as new, by the [firsts] months the accounts are known from.
  static String? _newest(
    Map<String, BudgetMonth> firsts,
    Set<String> used,
    BudgetMonth current,
  ) {
    bool isNew(String account) =>
        current.monthsAfter(firsts[account]!) <= enoughMonths;
    if (used.every(isNew)) return null;
    String? newest;
    for (final account in used.where(isNew)) {
      if (newest == null || firsts[account]!.compareTo(firsts[newest]!) > 0) {
        newest = account;
      }
    }
    return newest;
  }

  /// The average of a [figure] of [months], rounded to the cent; zero
  /// without a month.
  static int _average(
    List<MonthFigures> months,
    int Function(MonthFigures month) figure,
  ) => months.isEmpty
      ? 0
      : (months.fold(0, (sum, month) => sum + figure(month)) / months.length)
            .round();
}
