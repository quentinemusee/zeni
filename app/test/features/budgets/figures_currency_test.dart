import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/figures_currency.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

void main() {
  final chf = Currency('CHF');

  Future<Currency> shown(List<Currency> currencies) async {
    final container = ProviderContainer(
      overrides: [
        mainCurrencyProvider.overrideWithValue(Currency.eur),
        figuresCurrencyProvider.overrideWithValue(chf),
        budgetOverviewProvider.overrideWith(
          (ref) => Stream.value(
            BudgetOverview(
              spaceId: 's1',
              month: BudgetMonth(2026, 11),
              startsOn: DateTime(2026, 11),
              endsOn: DateTime(2026, 11, 30),
              summaries: [
                for (final currency in currencies)
                  MonthSummary(
                    income: Money.zero(currency),
                    spent: Money.zero(currency),
                    saved: Money.zero(currency),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(shownMonthCurrencyProvider, (_, _) {});
    await container.pump();
    final shown = container.read(shownMonthCurrencyProvider);
    return shown;
  }

  test('a month is told in the currency chosen, or in one it has', () async {
    expect(await shown([Currency.eur, chf]), chf);
    expect(await shown([Currency('USD'), Currency.eur]), Currency.eur);
    expect(await shown(const []), chf);
  });
}
