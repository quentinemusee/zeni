import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';

/// Something the space expects: a recurring operation or a yearly expense.
@immutable
sealed class UpcomingItem {
  const new(this.dueOn, this.amount);

  /// When it is due; already past when it is late.
  final DateTime dueOn;

  /// Its amount, negative for money going out.
  final Money amount;

  /// What is expected from [today] and within [days] days, soonest first:
  /// the [series] of the month and the [provisions].
  static List<UpcomingItem> list({
    required Iterable<RecurringSeries> series,
    required Iterable<Provision> provisions,
    required DateTime today,
    int days = 60,
  }) {
    final last = DateTime(today.year, today.month, today.day + days);
    return [
      for (final item in series)
        if (item.expected) UpcomingSeries(item),
      for (final provision in provisions)
        if (provision.upcoming case final upcoming?
            when !upcoming.dueOn.isAfter(last))
          UpcomingProvision(provision, upcoming.dueOn),
    ]..sort((a, b) {
      final byDate = a.dueOn.compareTo(b.dueOn);
      // By the figures alone: two of them may be in two currencies.
      return byDate != 0 ? byDate : a.amount.cents.compareTo(b.amount.cents);
    });
  }
}

/// A recurring operation expected this month.
final class UpcomingSeries extends UpcomingItem {
  /// Creates the item of [series].
  new(this.series) : super(series.nextDueOn, series.amount);

  /// The recurring operation.
  final RecurringSeries series;
}

/// A yearly expense whose due date comes.
final class UpcomingProvision extends UpcomingItem {
  /// Creates the item of [provision], due on [dueOn].
  new(this.provision, DateTime dueOn) : super(dueOn, -provision.amount);

  /// The yearly expense.
  final Provision provision;
}
