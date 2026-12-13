import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_filter.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Lets the user search and pick a past debit of [spaceId].
Future<AccountTransaction?> pickPastPayment(
  BuildContext context,
  String spaceId,
) => showModalBottomSheet<AccountTransaction>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.9,
    maxChildSize: 0.95,
    builder: (context, scrollController) =>
        PastPaymentList(spaceId: spaceId, scrollController: scrollController),
  ),
);

/// The past debits of a space, newest first, filtered by a search on the
/// label, the other party or the amount.
class PastPaymentList extends ConsumerStatefulWidget {
  /// Creates the list.
  const new({required this.spaceId, this.scrollController, super.key});

  /// The space whose debits are listed.
  final String spaceId;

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
    return TransactionFilter.fold(transaction.rawLabel).contains(needle) ||
        TransactionFilter.fold(transaction.counterparty ?? '')
            .contains(needle) ||
        TransactionFilter.fold(amount).contains(needle);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final needle = TransactionFilter.fold(_query.trim());
    final payments = [
      for (final transaction
          in ref.watch(transactionsProvider).value ?? <AccountTransaction>[])
        if (transaction.spaceId == widget.spaceId &&
            transaction.amount.isNegative &&
            !transaction.isTransfer &&
            _matches(transaction, needle))
          transaction,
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
                        transaction.counterparty ?? transaction.rawLabel,
                        maxLines: 2,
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
