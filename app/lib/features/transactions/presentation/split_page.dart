import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/domain/entities/transaction_split.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transaction_labels.dart';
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
    final splits = ref.watch(transactionSplitsProvider(transactionId)).value;
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.splitTitle)),
      body: transaction == null || splits == null
          ? const Center(child: CircularProgressIndicator())
          : SplitEditor(transaction: transaction, splits: splits),
    );
  }
}

class _Part {
  new(this.categoryId, [String text = ''])
    : controller = TextEditingController(text: text);

  String? categoryId;
  final TextEditingController controller;
}

/// The parts of a transaction being split: only the new parts are typed,
/// the first one keeps the rest.
class SplitEditor extends ConsumerStatefulWidget {
  /// Creates the editor.
  const new({required this.transaction, this.splits = const [], super.key});

  /// The transaction to split.
  final AccountTransaction transaction;

  /// Its parts so far, when it is already split.
  final List<TransactionSplit> splits;

  @override
  ConsumerState<SplitEditor> createState() => _SplitEditorState();
}

class _SplitEditorState extends ConsumerState<SplitEditor> {
  late final bool _again = widget.splits.length > 1;
  late String? _restCategory = _again
      ? widget.splits.first.categoryId
      : widget.transaction.categoryId;
  late final List<_Part> _parts = [
    if (_again)
      for (final split in widget.splits.skip(1))
        _Part(
          split.categoryId,
          Money(
            split.amount.cents.abs(),
            split.amount.currency,
          ).toInputString(decimalSeparator: decimalSeparatorOf(context)),
        )
    else
      _Part(null),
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
    final parts = [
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
    ];
    return SplitDraft(total, [
      SplitPart(
        categoryId: _restCategory,
        amount: SplitDraft(total, parts).remaining,
      ),
      ...parts,
    ]);
  }

  Future<String?> _pick(String? selected) =>
      pickCategory(context, widget.transaction.spaceId, selectedId: selected);

  void _remove(_Part part) {
    // The second of two quick taps finds it gone.
    if (!_parts.remove(part)) return;
    setState(part.controller.dispose);
  }

  Future<void> _save() async {
    // The parts of a shared expense need the server: said before anything
    // is asked, whatever the way that led here.
    if (widget.transaction.isShared && ReadOnly.refuses(context)) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final changes = ref.read(lateChangesProvider.notifier);
    final made = await ref
        .read(transactionsControllerProvider.notifier)
        .split(widget.transaction, _draft);
    if (made == null) return;
    tellKept(messenger, l10n, changes, made);
    if (mounted) closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesByIdProvider);
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final total = widget.transaction.amount;
    final draft = _draft;
    final rest = draft.parts.first.amount;
    final tooMuch = !rest.isZero && rest.isNegative != total.isNegative;
    String nameOf(String? id) => categories[id] == null
        ? l10n.transactionCategory
        : categoryName(l10n, categories[id]!);

    return ListView(
      padding: const EdgeInsets.all(16).aboveNavigationBar(context),
      children: [
        Text(
          l10n.splitOf(
            widget.transaction.title,
            l10n.formatMoney(Money(total.cents.abs(), total.currency)),
          ),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: CategoryAvatar(category: categories[_restCategory]),
            title: Text(nameOf(_restCategory)),
            subtitle: Text(l10n.splitRest),
            trailing: Text(
              l10n.formatMoney(
                Money(tooMuch ? 0 : rest.cents.abs(), total.currency),
              ),
              style: theme.textTheme.titleMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            onTap: () async {
              final picked = await _pick(_restCategory);
              if (picked != null) setState(() => _restCategory = picked);
            },
          ),
        ),
        for (final part in _parts)
          Padding(
            // Removing a part leaves the fields of the others alone.
            key: ObjectKey(part),
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () async {
                      final picked = await _pick(part.categoryId);
                      if (picked != null) {
                        setState(() => part.categoryId = picked);
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                      child: Row(
                        children: [
                          CategoryAvatar(category: categories[part.categoryId]),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              nameOf(part.categoryId),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: part.categoryId == null
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                            ),
                          ),
                        ],
                      ),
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
                    textAlign: TextAlign.end,
                    decoration: InputDecoration(labelText: l10n.splitAmount),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                if (_parts.length > 1)
                  IconButton(
                    tooltip: l10n.delete,
                    onPressed: () => _remove(part),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => setState(() => _parts.add(_Part(null))),
            icon: const Icon(Icons.add),
            label: Text(l10n.splitAddPart),
          ),
        ),
        if (tooMuch)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 16, right: 16),
            child: Text(
              l10n.splitTooMuch,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        SaveButton(onPressed: busy || !draft.isValid ? null : _save),
      ],
    );
  }
}
