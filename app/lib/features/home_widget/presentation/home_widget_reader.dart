import 'dart:convert';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/presentation/budget_labels.dart';
import 'package:zeni/features/home/domain/entities/month_timeline.dart';
import 'package:zeni/features/home/presentation/available_pace.dart';
import 'package:zeni/features/home_widget/domain/entities/widget_month.dart';
import 'package:zeni/features/home_widget/domain/usecases/read_widget_months.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/sharing/presentation/space_switcher.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';

part 'home_widget_reader.g.dart';

/// What the widget of the home screen shows when it only has [text] to tell.
String homeWidgetMessage(String text) => jsonEncode({'message': text});

/// Reads in the cache what the widget of the home screen shows, ready to draw:
/// its Android side (WidgetContent.kt) only picks the page of the day.
class HomeWidgetReader {
  /// Creates the reader.
  const new(this._months, this._transactions, this._lastSync);

  /// The budgets a widget has room for.
  static const _budgets = 3;

  final ReadWidgetMonths _months;
  final TransactionsRepository _transactions;
  final LastSyncStore _lastSync;

  /// The pages of each space from [today] on, [selectedSpaceId] first shown.
  /// With [amountsHidden], dots stand for the amounts, as in the app.
  Future<String> read(
    AppLocalizations l10n, {
    required DateTime today,
    required String? selectedSpaceId,
    required bool amountsHidden,
  }) async {
    final months = await _months(today);
    final categories = await _transactions.watchCategories().first;
    final syncedAt = await _lastSync.watch().first;
    if (months.isEmpty || syncedAt == null) {
      return homeWidgetMessage(l10n.widgetNothing);
    }
    String write(Money amount) =>
        amountsHidden ? l10n.amountHidden : l10n.formatMoney(amount);
    // Where room is counted, a line of a small widget: to the unit.
    String round(Money amount) =>
        amountsHidden ? l10n.amountHidden : l10n.formatRoundMoney(amount);
    final byId = {for (final category in categories) category.id: category};
    final spaces = months.map((month) => month.space);
    return jsonEncode({
      'shown': (shownSpace(spaces, selectedSpaceId) ?? spaces.first).id,
      'ended': l10n.widgetMonthOver,
      'spaces': [
        for (final month in months)
          {
            'id': month.space.id,
            'name': spaceLabel(l10n, month.space),
            'show': l10n.widgetShowSpace(spaceLabel(l10n, month.space)),
            'days': [
              for (final day in month.days)
                _page(l10n, month, day, syncedAt.toLocal(), byId, write, round),
            ],
          },
      ],
    });
  }

  static Map<String, Object?> _page(
    AppLocalizations l10n,
    WidgetMonth month,
    MonthTimeline timeline,
    DateTime syncedAt,
    Map<String, Category> categories,
    String Function(Money amount) write,
    String Function(Money amount) round,
  ) {
    final MonthTimeline(:todayIndex, :available, :status) = timeline;
    final date = timeline.today.date;
    final isFresh =
        date.year == syncedAt.year &&
        date.month == syncedAt.month &&
        date.day == syncedAt.day;
    final day = l10n.formatShortDate(syncedAt);
    final overview = month.overview;
    final watched = overview.toWatch(date).take(_budgets);
    return {
      'date': _isoDate(date),
      'label': isFresh ? l10n.headerAvailable : l10n.widgetAvailableOn(day),
      // For a widget too small to say more.
      'asOf': isFresh ? null : l10n.widgetAsOf(day),
      'amount': write(available),
      'negative': available.isNegative,
      'pace': availablePace(l10n, timeline, write: round),
      'share': _share(timeline.spentShare(todayIndex)),
      'elapsed': _share(timeline.elapsedShare(todayIndex)),
      'status': status.name,
      'statusLabel': status.label(l10n),
      'budgets': [
        for (final budget in watched)
          {
            'id': budget.budgetId,
            'name': switch (categories[budget.categoryId]) {
              final category? => categoryName(l10n, category),
              null => '',
            },
            'left': budget.remaining.isNegative
                ? l10n.budgetOver(round(-budget.remaining))
                : l10n.budgetLeft(round(budget.remaining)),
            'share': _share(budget.spentShare),
            'status': budget
                .status(
                  today: date,
                  startsOn: overview.startsOn,
                  endsOn: overview.endsOn,
                )
                .name,
          },
      ],
      'note': watched.isEmpty && overview.categoryBudgets.isNotEmpty
          ? l10n.widgetBudgetsFine
          : null,
    };
  }

  static String _isoDate(DateTime date) =>
      date.toIso8601String().split('T').first;

  /// What a stroke can draw, short enough to read.
  static double _share(double share) =>
      (share.clamp(0, 1) * 1000).round() / 1000;
}

@Riverpod(keepAlive: true)
HomeWidgetReader homeWidgetReader(Ref ref) => HomeWidgetReader(
  ReadWidgetMonths(
    ref.watch(spacesRepositoryProvider),
    ref.watch(budgetsRepositoryProvider),
    ref.watch(provisionsRepositoryProvider),
  ),
  ref.watch(savedTransactionsRepositoryProvider),
  ref.watch(lastSyncStoreProvider),
);
