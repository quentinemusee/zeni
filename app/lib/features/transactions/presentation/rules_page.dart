import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/categorization_rule.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The categorization rules: learnt from corrections, or added by hand.
class RulesPage extends ConsumerWidget {
  const new({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref, String spaceId) async {
    final l10n = context.l10n;
    final fragment = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.ruleAdd),
        content: TextField(
          controller: fragment,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.ruleFragment),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(fragment.text.trim()),
            child: Text(l10n.splitChooseCategory),
          ),
        ],
      ),
    );
    fragment.dispose();
    if (text == null || text.isEmpty || !context.mounted) return;
    final categoryId = await pickCategory(context, spaceId);
    if (categoryId == null) return;
    final created = await ref
        .read(transactionsControllerProvider.notifier)
        .createRule(spaceId, text, categoryId);
    if (created && context.mounted) notifyAgreement(context, ref);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    CategorizationRule rule,
  ) async {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(l10n.ruleDeleteConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
    final deleted = await ref
        .read(transactionsControllerProvider.notifier)
        .deleteRule(rule.id);
    if (deleted && context.mounted) notifyAgreement(context, ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spaceId = ref.watch(currentSpaceProvider).value?.id;
    final rules = ref.watch(categorizationRulesProvider).value ?? [];
    final categories = ref.watch(categoriesByIdProvider);
    final busy = ref.watch(transactionsControllerProvider).isLoading;

    ref.listen(transactionsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.rulesTitle)),
      floatingActionButton: spaceId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: busy ? null : () => _add(context, ref, spaceId),
              icon: const Icon(Icons.add),
              label: Text(l10n.ruleAdd),
            ),
      body: rules.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l10n.rulesEmpty, textAlign: TextAlign.center),
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final rule in rules)
                  ListTile(
                    leading: CategoryAvatar(
                      category: categories[rule.categoryId],
                    ),
                    title: Text(rule.pattern),
                    subtitle: Text(
                      [
                        switch (rule.matchKind) {
                          RuleMatchKind.exact => l10n.ruleExact,
                          RuleMatchKind.contains => l10n.ruleContains,
                        },
                        if (categories[rule.categoryId] case final category?)
                          categoryName(l10n, category),
                      ].join(' → '),
                    ),
                    trailing: IconButton(
                      tooltip: l10n.delete,
                      onPressed: busy
                          ? null
                          : () => _delete(context, ref, rule),
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ),
              ],
            ),
    );
  }
}
