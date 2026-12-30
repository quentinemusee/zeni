import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/home_widget/domain/entities/widget_month.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/domain/repositories/spaces_repository.dart';

/// Reads, in the cache, what the widget of the home screen tells about each
/// space of the user.
final class ReadWidgetMonths {
  /// Creates the use case.
  const new(this._spaces, this._budgets, this._provisions);

  final SpacesRepository _spaces;
  final BudgetsRepository _budgets;
  final ProvisionsRepository _provisions;

  /// The spaces seen from [today], in the order they show. One without a
  /// current account, or not fetched this month, has nothing to tell.
  Future<List<WidgetMonth>> call(DateTime today) async {
    final months = <WidgetMonth>[];
    for (final space in sortedSpaces(await _spaces.watchSpaces().first)) {
      final month = BudgetMonth.containing(
        today,
        startDay: space.budgetMonthStartDay,
      );
      final overview = await _budgets.watchOverview(space.id, month).first;
      final header = mainHeader(
        await _provisions.watchHeader(space.id).first,
        space.mainCurrency,
      );
      if (overview == null || header == null) continue;
      months.add(
        WidgetMonth.build(
          space: space,
          header: header,
          overview: overview,
          today: today,
        ),
      );
    }
    return months;
  }
}
