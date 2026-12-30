import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/zeni_colors.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/money_flow.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_day.dart';
import 'package:zeni/features/transactions/presentation/transaction_tile.dart';

/// Transactions by day, newest first, with what each budget month moved
/// when there are several.
class TransactionsSliver extends ConsumerStatefulWidget {
  /// Creates the list of [transactions].
  const new({
    required this.transactions,
    this.showAccounts = true,
    this.transfers = false,
    super.key,
  });

  /// The transactions, in any order. The list is laid out again only when
  /// it is another object.
  final List<AccountTransaction> transactions;

  /// Whether to name the account of each one.
  final bool showAccounts;

  /// Whether the transfers between accounts count in the totals, as they do
  /// for a single account.
  final bool transfers;

  @override
  ConsumerState<TransactionsSliver> createState() => _TransactionsSliverState();
}

sealed class _Row {
  const new();
}

class _MonthRow extends _Row {
  const new(this.month, this.flows);

  final BudgetMonth month;
  final List<MoneyFlow> flows;
}

class _DayRow extends _Row {
  const new(this.day, this.flows);

  final TransactionDay day;
  final List<MoneyFlow> flows;
}

class _TransactionRow extends _Row {
  const new(this.transaction);

  final AccountTransaction transaction;
}

class _TransactionsSliverState extends ConsumerState<TransactionsSliver> {
  List<AccountTransaction>? _laidOut;
  int? _startDay;
  Currency? _main;
  List<_Row> _rows = const [];

  List<_Row> _layOut(int startDay, Currency main) {
    if (identical(_laidOut, widget.transactions) &&
        _startDay == startDay &&
        _main == main) {
      return _rows;
    }
    _laidOut = widget.transactions;
    _startDay = startDay;
    _main = main;
    List<MoneyFlow> flows(Iterable<AccountTransaction> transactions) =>
        MoneyFlow.each(transactions, transfers: widget.transfers, main: main);
    final months = <BudgetMonth, List<TransactionDay>>{};
    for (final day in TransactionDay.group(widget.transactions)) {
      final month = BudgetMonth.containing(day.date, startDay: startDay);
      (months[month] ??= []).add(day);
    }
    return _rows = [
      for (final MapEntry(key: month, value: days) in months.entries) ...[
        if (months.length > 1)
          _MonthRow(month, flows(days.expand((day) => day.transactions))),
        for (final day in days) ...[
          _DayRow(day, flows(day.transactions)),
          for (final transaction in day.transactions)
            _TransactionRow(transaction),
        ],
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final today = ref.watch(clockProvider);
    final rows = _layOut(
      ref.watch(
        currentSpaceProvider.select(
          (space) => space.value?.budgetMonthStartDay ?? 1,
        ),
      ),
      ref.watch(mainCurrencyProvider),
    );
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) => switch (rows[index]) {
        _MonthRow(:final month, :final flows) => _MonthHeader(
          title: context.l10n.formatMonth(month.key, today).capitalized,
          flows: flows,
        ),
        _DayRow(:final day, :final flows) => _DayHeader(
          title: context.l10n.formatDay(day.date, today).capitalized,
          // Alone, a transaction already tells the total of its day.
          flows: day.transactions.length > 1 ? flows : const [],
        ),
        _TransactionRow(:final transaction) => TransactionTile(
          key: ValueKey(transaction.id),
          transaction: transaction,
          showAccount: widget.showAccounts,
        ),
      },
    );
  }
}

class _MonthHeader extends StatelessWidget {
  const new({required this.title, required this.flows});

  final String title;

  /// What moved, one line per currency.
  final List<MoneyFlow> flows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final flow in flows)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!flow.incoming.isZero) ...[
                      Semantics(
                        label: l10n.flowIn,
                        child: Text(
                          '+${context.roundMoney(flow.incoming)}',
                          style: style?.copyWith(
                            color: context.zeniColors.income,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    if (!flow.outgoing.isZero)
                      Semantics(
                        label: l10n.flowOut,
                        child: Text(
                          context.roundMoney(-flow.outgoing),
                          style: style,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const new({required this.title, required this.flows});

  final String title;

  /// What moved, one line per currency.
  final List<MoneyFlow> flows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(title, style: style)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final flow in flows)
                if (!flow.net.isZero)
                  Text(
                    context.money(flow.net, signed: true),
                    style: style?.copyWith(
                      fontWeight: FontWeight.w400,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
