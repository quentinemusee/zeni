import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/domain/repositories/budgets_repository.dart';
import 'package:zeni/features/home_widget/domain/entities/widget_month.dart';
import 'package:zeni/features/home_widget/domain/usecases/read_widget_months.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/repositories/provisions_repository.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

import '../../../helpers/fakes.dart';

class _MockBudgets extends Mock implements BudgetsRepository;

class _MockProvisions extends Mock implements ProvisionsRepository;

const _personal = Space(id: 'me', kind: SpaceKind.personal);
const _home = Space(
  id: 'home',
  kind: SpaceKind.shared,
  name: 'Home',
  budgetMonthStartDay: 25,
);

/// 620 € available until the end of the month.
const _header = BalanceHeader(
  balance: Money.eur(100000),
  reserved: Money.eur(30000),
  plannedOut: Money.eur(8000),
  plannedIn: Money.eur(0),
  available: Money.eur(62000),
  monthEnd: Money.eur(92000),
);

BudgetOverview _overview({
  String spaceId = 'me',
  DateTime? startsOn,
  DateTime? endsOn,
  int? budget,
}) => BudgetOverview(
  spaceId: spaceId,
  month: BudgetMonth(2026, 12),
  startsOn: startsOn ?? DateTime(2026, 12),
  endsOn: endsOn ?? DateTime(2026, 12, 31),
  summaries: const [
    MonthSummary(
      income: Money.eur(250000),
      spent: Money.eur(40000),
      saved: Money.eur(0),
    ),
  ],
  budgets: [
    if (budget != null)
      BudgetProgress(
        budgetId: 'total',
        amount: Money.eur(budget),
        carried: const Money.eur(0),
        available: Money.eur(budget),
        spent: const Money.eur(40000),
        rollover: false,
      ),
  ],
);

void main() {
  group('WidgetMonth', () {
    test('has a page for each day left of the month', () {
      final month = WidgetMonth.build(
        space: _personal,
        header: _header,
        overview: _overview(),
        // The evening before the clocks change nothing: days are counted.
        today: DateTime(2026, 12, 22, 23, 30),
      );
      expect(month.space, _personal);
      expect(month.overview.spaceId, 'me');
      expect(
        [for (final day in month.days) day.today.date],
        [for (var day = 22; day <= 31; day++) DateTime(2026, 12, day)],
      );
      // The amount does not move without news; what it allows each day does.
      expect(
        {for (final day in month.days) day.available},
        {const Money.eur(62000)},
      );
      expect(month.days.first.perDay, const Money.eur(6200));
      expect(month.days.last.daysLeft, 1);
      expect(month.days.last.perDay, const Money.eur(62000));
    });

    test('counts what the month budget leaves', () {
      final month = WidgetMonth.build(
        space: _personal,
        header: _header,
        overview: _overview(budget: 50000),
        today: DateTime(2026, 12, 31),
      );
      expect(month.days.single.budgetSetsPace, isTrue);
      expect(month.days.single.perDay, const Money.eur(10000));
      expect(month.days.single.today.spent, const Money.eur(40000));
    });

    test('has as many pages when the clocks change', () {
      final month = WidgetMonth.build(
        space: _personal,
        header: _header,
        overview: _overview(
          startsOn: DateTime(2027, 3),
          endsOn: DateTime(2027, 3, 31),
        ),
        today: DateTime(2027, 3, 27, 12),
      );
      expect(
        [for (final day in month.days) day.today.date.day],
        [27, 28, 29, 30, 31],
      );
    });
  });

  group('ReadWidgetMonths', () {
    late MockSpacesRepository spaces;
    late _MockBudgets budgets;
    late _MockProvisions provisions;
    late ReadWidgetMonths read;
    final today = DateTime(2026, 12, 26);

    setUpAll(() => registerFallbackValue(BudgetMonth(2026, 1)));

    setUp(() {
      spaces = MockSpacesRepository();
      budgets = _MockBudgets();
      provisions = _MockProvisions();
      read = ReadWidgetMonths(spaces, budgets, provisions);
      when(spaces.watchSpaces)
          .thenAnswer((_) => Stream.value([_home, _personal]));
      when(() => budgets.watchOverview('me', any()))
          .thenAnswer((_) => Stream.value(_overview()));
      when(() => budgets.watchOverview('home', any())).thenAnswer(
        (_) => Stream.value(
          _overview(
            spaceId: 'home',
            startsOn: DateTime(2026, 12, 25),
            endsOn: DateTime(2027, 1, 24),
          ),
        ),
      );
      when(() => provisions.watchHeader(any()))
          .thenAnswer((_) => Stream.value([_header]));
    });

    test('reads the current month of each space', () async {
      final months = await read(today);
      expect([for (final month in months) month.space.id], ['me', 'home']);
      expect([for (final month in months) month.days.length], [6, 30]);
      verify(() => budgets.watchOverview('me', BudgetMonth(2026, 12)));
      verify(() => budgets.watchOverview('home', BudgetMonth(2026, 12)));
    });

    test('leaves out a space without figures', () async {
      when(() => budgets.watchOverview('home', any()))
          .thenAnswer((_) => Stream.value(null));
      expect([for (final month in await read(today)) month.space.id], ['me']);

      when(() => provisions.watchHeader('me'))
          .thenAnswer((_) => Stream.value(const []));
      expect(await read(today), isEmpty);
    });
  });
}
