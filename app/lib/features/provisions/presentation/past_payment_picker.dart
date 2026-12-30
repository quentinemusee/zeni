import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Lets the user search and pick a past debit of [spaceId] in [currency]: one
/// in another would never be recognized as a payment of the expense.
Future<AccountTransaction?> pickPastPayment(
  BuildContext context,
  String spaceId, {
  required Currency currency,
}) => showSheet<AccountTransaction>(
  context,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.9,
    maxChildSize: 0.95,
    builder: (context, scrollController) => PastPaymentList(
      spaceId: spaceId,
      currency: currency,
      scrollController: scrollController,
    ),
  ),
);

/// The past debits of a space in one currency, newest first, filtered by a
/// search on the label, the other party or the amount.
class PastPaymentList extends ConsumerStatefulWidget {
  /// Creates the list.
  const new({
    required this.spaceId,
    required this.currency,
    this.scrollController,
    super.key,
  });

  /// The space whose debits are listed.
  final String spaceId;

  /// The currency of the expense.
  final Currency currency;

  /// The sheet's scroll controller.
  final ScrollController? scrollController;

  /// The most payments shown at once.
  static const shownMax = 100;

  @override
  ConsumerState<PastPaymentList> createState() => _PastPaymentListState();
}

class _PastPaymentListState extends ConsumerState<PastPaymentList> {
  String _query = '';

  bool _matches(AccountTransaction transaction, String needle) {
    if (needle.isEmpty) return true;
    final amount = context.l10n.formatMoney(-transaction.amount);
    return foldText(transaction.rawLabel).contains(needle) ||
        foldText(transaction.title).contains(needle) ||
        foldText(amount).contains(needle);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final needle = foldText(_query.trim());
    final debits = [
      for (final transaction
          in ref.watch(transactionsProvider).value ?? <AccountTransaction>[])
        if (transaction.spaceId == widget.spaceId &&
            transaction.amount.isNegative &&
            !transaction.isTransfer &&
            _matches(transaction, needle))
          transaction,
    ];
    final payments = [
      for (final transaction in debits)
        if (transaction.amount.currency == widget.currency) transaction,
    ]..sort((a, b) => b.bookedAt.compareTo(a.bookedAt));
    final shown = payments.take(PastPaymentList.shownMax).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            autofocus: true,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: l10n.provisionSearch,
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        if (payments.length < debits.length)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              l10n.provisionSearchCurrency(widget.currency.code),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        Expanded(
          child: shown.isEmpty
              ? Center(child: Text(l10n.provisionSearchEmpty))
              : ListView.builder(
                  controller: widget.scrollController,
                  itemCount: shown.length,
                  itemBuilder: (context, index) {
                    final transaction = shown[index];
                    return ListTile(
                      title: Text(
                        transaction.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(l10n.formatDate(transaction.bookedAt)),
                      trailing: Text(l10n.formatMoney(transaction.amount)),
                      onTap: () => Navigator.of(context).pop(transaction),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
