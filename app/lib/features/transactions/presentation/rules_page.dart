import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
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
    final controller = ref.read(transactionsControllerProvider.notifier);
    final fragment = await askText(
      context,
      title: l10n.ruleAdd,
      label: l10n.ruleFragment,
      action: l10n.splitChooseCategory,
    );
    if (fragment == null || !context.mounted) return;
    final categoryId = await pickCategory(context, spaceId);
    if (categoryId == null) return;
    final created = await controller.createRule(spaceId, fragment, categoryId);
    if (created && context.mounted) notifyAgreement(context, ref);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    CategorizationRule rule,
  ) async {
    final controller = ref.read(transactionsControllerProvider.notifier);
    if (!await confirmDelete(context, context.l10n.ruleDeleteConfirm)) return;
    final deleted = await controller.deleteRule(rule.id);
    if (deleted && context.mounted) notifyAgreement(context, ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spaceId = ref.watch(currentSpaceProvider).value?.id;
    final rules = ref.watch(categorizationRulesProvider).value ?? [];
    final categories = ref.watch(categoriesByIdProvider);
    final busy = ref.watch(transactionsControllerProvider).isLoading;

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
              child: EmptyState(
                icon: Icons.auto_fix_high_outlined,
                title: l10n.rulesEmpty,
              ),
            )
          : ListView(
              padding: const EdgeInsets.only(bottom: 96)
                  .aboveNavigationBar(context),
              children: [
                for (final rule in rules)
                  ListTile(
                    leading: CategoryAvatar(
                      category: categories[rule.categoryId],
                    ),
                    title: Text(rule.pattern),
                    subtitle: switch (categories[rule.categoryId]) {
                      null => null,
                      final category => Text(
                        switch (rule.matchKind) {
                          RuleMatchKind.exact => l10n.ruleExact,
                          RuleMatchKind.contains => l10n.ruleContains,
                        }(categoryName(l10n, category)),
                      ),
                    },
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
