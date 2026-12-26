import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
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
  const new(this.month, this.flow);

  final BudgetMonth month;
  final MoneyFlow flow;
}

class _DayRow extends _Row {
  const new(this.day, this.flow);

  final TransactionDay day;
  final MoneyFlow flow;
}

class _TransactionRow extends _Row {
  const new(this.transaction);

  final AccountTransaction transaction;
}

class _TransactionsSliverState extends ConsumerState<TransactionsSliver> {
  List<AccountTransaction>? _laidOut;
  int? _startDay;
  List<_Row> _rows = const [];

  List<_Row> _layOut(int startDay) {
    if (identical(_laidOut, widget.transactions) && _startDay == startDay) {
      return _rows;
    }
    _laidOut = widget.transactions;
    _startDay = startDay;
    MoneyFlow flow(Iterable<AccountTransaction> transactions) =>
        MoneyFlow.of(transactions, transfers: widget.transfers);
    final months = <BudgetMonth, List<TransactionDay>>{};
    for (final day in TransactionDay.group(widget.transactions)) {
      final month = BudgetMonth.containing(day.date, startDay: startDay);
      (months[month] ??= []).add(day);
    }
    return _rows = [
      for (final MapEntry(key: month, value: days) in months.entries) ...[
        if (months.length > 1)
          _MonthRow(month, flow(days.expand((day) => day.transactions))),
        for (final day in days) ...[
          _DayRow(day, flow(day.transactions)),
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
    );
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) => switch (rows[index]) {
        _MonthRow(:final month, :final flow) => _MonthHeader(
          title: context.l10n.formatMonth(month.key, today).capitalized,
          flow: flow,
        ),
        _DayRow(:final day, :final flow) => _DayHeader(
          title: context.l10n.formatDay(day.date, today).capitalized,
          // Alone, a transaction already tells the total of its day.
          flow: day.transactions.length > 1 ? flow : null,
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
  const new({required this.title, required this.flow});

  final String title;
  final MoneyFlow flow;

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
          if (!flow.incoming.isZero) ...[
            Semantics(
              label: l10n.flowIn,
              child: Text(
                '+${context.roundMoney(flow.incoming)}',
                style: style?.copyWith(color: context.zeniColors.income),
              ),
            ),
            const SizedBox(width: 12),
          ],
          if (!flow.outgoing.isZero)
            Semantics(
              label: l10n.flowOut,
              child: Text(context.roundMoney(-flow.outgoing), style: style),
            ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const new({required this.title, this.flow});

  final String title;
  final MoneyFlow? flow;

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
          if (flow case final flow? when !flow.net.isZero)
            Text(
              context.money(flow.net, signed: true),
              style: style?.copyWith(
                fontWeight: FontWeight.w400,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
        ],
      ),
    );
  }
}
