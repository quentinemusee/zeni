import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/month_summary.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/months_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

part 'figures_currency.g.dart';

/// The currency the user asked to read the months in; `null` until they do,
/// and again in another space.
@riverpod
class ChosenCurrency extends _$ChosenCurrency {
  @override
  Currency? build() {
    ref.watch(currentSpaceProvider.select((space) => space.value?.id));
    return null;
  }

  /// Tells the months in [currency].
  void choose(Currency currency) {
    if (state != currency) state = currency;
  }
}

/// The currencies the space shown has figures in, over the months known and
/// the one the budgets show: the main one first, then by code.
@riverpod
List<Currency> figureCurrencies(Ref ref) => mainFirst([
  for (final summaries in [
    ...?ref.watch(monthSummariesProvider).value?.values,
    ?ref.watch(budgetOverviewProvider).value?.summaries,
  ])
    for (final MonthSummary(:currency) in summaries) currency,
], ref.watch(mainCurrencyProvider));

/// The currency the months and how one went are told in: the one the user
/// asked for, else the main one of the space, or the first it has figures in.
/// Amounts of two currencies are never added.
@riverpod
Currency figuresCurrency(Ref ref) {
  final offered = ref.watch(figureCurrenciesProvider);
  final chosen = ref.watch(chosenCurrencyProvider);
  return chosen != null && offered.contains(chosen)
      ? chosen
      : offered.firstOrNull ?? ref.watch(mainCurrencyProvider);
}

/// The currency the month shown is told in: the one of the figures, or the
/// first this month has when it has nothing in it.
@riverpod
Currency shownMonthCurrency(Ref ref) {
  final currency = ref.watch(figuresCurrencyProvider);
  final offered =
      ref
          .watch(budgetOverviewProvider)
          .value
          ?.currencies(ref.watch(mainCurrencyProvider)) ??
      const [];
  return offered.contains(currency)
      ? currency
      : offered.firstOrNull ?? currency;
}

/// Lets the user read the months in another currency, when there are figures
/// in several. Nothing otherwise.
class CurrencySwitch extends ConsumerWidget {
  /// Creates the switch between the currencies of every month.
  const new({super.key}) : month = null;

  /// Creates the switch between those of [month] alone.
  const new ofMonth(BudgetOverview this.month, {super.key});

  /// The month told, `null` for all of them.
  final BudgetOverview? month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = this.month;
    final offered = month == null
        ? ref.watch(figureCurrenciesProvider)
        : month.currencies(ref.watch(mainCurrencyProvider));
    if (offered.length < 2) return const SizedBox.shrink();
    final shown = month == null
        ? ref.watch(figuresCurrencyProvider)
        : ref.watch(shownMonthCurrencyProvider);
    return Semantics(
      container: true,
      label: context.l10n.figuresCurrency,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final currency in offered)
              ChoiceChip(
                label: Text(currency.code),
                selected: currency == shown,
                onSelected: (_) =>
                    ref.read(chosenCurrencyProvider.notifier).choose(currency),
              ),
          ],
        ),
      ),
    );
  }
}
