import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Splits a transaction into several categories.
class SplitPage extends ConsumerWidget {
  /// Creates the page for [transactionId].
  const new({required this.transactionId, super.key});

  /// The transaction to split.
  final String transactionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transaction = (ref.watch(transactionsProvider).value ?? [])
        .where((t) => t.id == transactionId)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.splitTitle)),
      body: transaction == null
          ? const Center(child: CircularProgressIndicator())
          : SplitEditor(transaction: transaction),
    );
  }
}

class _Part {
  new(this.categoryId, Money amount)
    : controller = TextEditingController(
        text: amount.isZero
            ? ''
            : Money(
                amount.cents.abs(),
                amount.currency,
              ).toInputString(decimalSeparator: ','),
      );

  String? categoryId;
  final TextEditingController controller;
}

/// The parts of a transaction being split.
class SplitEditor extends ConsumerStatefulWidget {
  /// Creates the editor.
  const new({required this.transaction, super.key});

  /// The transaction to split.
  final AccountTransaction transaction;

  @override
  ConsumerState<SplitEditor> createState() => _SplitEditorState();
}

class _SplitEditorState extends ConsumerState<SplitEditor> {
  late final List<_Part> _parts = [
    _Part(widget.transaction.categoryId, widget.transaction.amount),
    _Part(null, Money(0, widget.transaction.amount.currency)),
  ];

  @override
  void dispose() {
    for (final part in _parts) {
      part.controller.dispose();
    }
    super.dispose();
  }

  SplitDraft get _draft {
    final total = widget.transaction.amount;
    final sign = total.isNegative ? -1 : 1;
    return SplitDraft(total, [
      for (final part in _parts)
        SplitPart(
          categoryId: part.categoryId,
          amount: Money(
            sign *
                (Money.tryParse(part.controller.text, total.currency)?.cents ??
                        0)
                    .abs(),
            total.currency,
          ),
        ),
    ]);
  }

  Future<void> _save() async {
    final saved = await ref
        .read(transactionsControllerProvider.notifier)
        .split(widget.transaction.id, _draft);
    if (saved && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final categories = ref.watch(categoriesByIdProvider);
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final draft = _draft;

    ref.listen(transactionsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          widget.transaction.rawLabel,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text(l10n.formatMoney(widget.transaction.amount)),
        const SizedBox(height: 16),
        for (final (index, part) in _parts.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await pickCategory(
                        context,
                        widget.transaction.spaceId,
                        selectedId: part.categoryId,
                      );
                      if (picked != null) {
                        setState(() => part.categoryId = picked);
                      }
                    },
                    icon: CategoryAvatar(
                      category: categories[part.categoryId],
                      radius: 12,
                    ),
                    label: Text(
                      categories[part.categoryId] == null
                          ? l10n.splitChooseCategory
                          : categoryName(l10n, categories[part.categoryId]!),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: part.controller,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.splitAmount,
                      isDense: true,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                IconButton(
                  tooltip: l10n.delete,
                  onPressed: _parts.length <= 2
                      ? null
                      : () => setState(() {
                          _parts.removeAt(index).controller.dispose();
                        }),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        TextButton.icon(
          onPressed: () => setState(
            () => _parts.add(
              _Part(null, Money(0, widget.transaction.amount.currency)),
            ),
          ),
          icon: const Icon(Icons.add),
          label: Text(l10n.splitAddPart),
        ),
        const SizedBox(height: 8),
        Text(
          l10n.splitRemaining(
            l10n.formatMoney(
              Money(draft.remaining.cents.abs(), draft.remaining.currency),
            ),
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: busy || !draft.isValid ? null : _save,
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
