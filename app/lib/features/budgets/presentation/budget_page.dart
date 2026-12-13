import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/domain/entities/budget_overview.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Creates a budget, or edits the one with [budgetId] (from the month
/// shown on the home screen).
class BudgetPage extends ConsumerWidget {
  /// Creates the page.
  const new({this.budgetId, super.key});

  /// The budget to edit; null to create one.
  final String? budgetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(budgetOverviewProvider).value;
    final budget = budgetId == null
        ? null
        : overview?.budgets.where((b) => b.budgetId == budgetId).firstOrNull;
    if (budgetId != null && budget == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return _BudgetForm(
      key: ValueKey(budget?.budgetId),
      budget: budget,
      currency: _currencyOf(overview, budget),
    );
  }

  static Currency _currencyOf(
    BudgetOverview? overview,
    BudgetProgress? budget,
  ) =>
      budget?.amount.currency ??
      overview?.summaries.firstOrNull?.currency ??
      Currency.eur;
}

/// What a budget limits: a category, or every expense.
sealed class _Target {
  const new();
}

final class _Total extends _Target {
  const new();
}

final class _OfCategory extends _Target {
  const new(this.categoryId);

  final String categoryId;
}

class _BudgetForm extends ConsumerStatefulWidget {
  const new({required this.budget, required this.currency, super.key});

  final BudgetProgress? budget;
  final Currency currency;

  @override
  ConsumerState<_BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends ConsumerState<_BudgetForm> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  _Target? _target;
  late bool _rollover;
  bool _amountInitialized = false;

  @override
  void initState() {
    super.initState();
    final budget = widget.budget;
    _rollover = budget?.rollover ?? false;
    if (budget != null) {
      _target = budget.categoryId == null
          ? const _Total()
          : _OfCategory(budget.categoryId!);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final budget = widget.budget;
    if (!_amountInitialized && budget != null) {
      _amount.text = budget.amount.toInputString(
        decimalSeparator: decimalSeparatorOf(context),
      );
    }
    _amountInitialized = true;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickTarget() async {
    final space = ref.read(currentSpaceProvider).value;
    if (space == null) return;
    final picked = await showModalBottomSheet<_Target>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scrollController) => _TargetPicker(
          spaceId: space.id,
          scrollController: scrollController,
        ),
      ),
    );
    if (picked != null) setState(() => _target = picked);
  }

  Future<void> _save() async {
    final target = _target;
    if (!(_formKey.currentState?.validate() ?? false) || target == null) {
      return;
    }
    final saved = await ref
        .read(budgetsControllerProvider.notifier)
        .setBudget(
          categoryId: switch (target) {
            _Total() => null,
            _OfCategory(:final categoryId) => categoryId,
          },
          amount: Money.tryParse(_amount.text, widget.currency)!,
          rollover: _rollover,
        );
    if (saved && mounted) {
      notifyAgreement(context, ref);
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _delete() async {
    final budget = widget.budget!;
    if (!await confirmDelete(context, context.l10n.budgetDeleteConfirm)) {
      return;
    }
    final deleted = await ref
        .read(budgetsControllerProvider.notifier)
        .deleteBudget(budget.budgetId);
    if (deleted && mounted) {
      notifyAgreement(context, ref);
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(budgetsControllerProvider).isLoading;
    final categories = ref.watch(categoriesByIdProvider);
    final target = _target;
    final category = switch (target) {
      _OfCategory(:final categoryId) => categories[categoryId],
      _ => null,
    };

    ref.listen(budgetsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.budgetTitle),
        actions: [
          if (widget.budget != null)
            IconButton(
              tooltip: l10n.delete,
              icon: const Icon(Icons.delete_outline),
              onPressed: busy ? null : _delete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: category == null
                  ? const CircleAvatar(child: Icon(Icons.functions))
                  : CategoryAvatar(category: category),
              title: Text(switch (target) {
                null => l10n.budgetChooseCategory,
                _Total() => l10n.budgetTotal,
                _OfCategory() =>
                  category == null ? '' : categoryName(l10n, category),
              }),
              subtitle: Text(l10n.budgetCategory),
              trailing: widget.budget == null
                  ? const Icon(Icons.chevron_right)
                  : null,
              onTap: widget.budget == null ? _pickTarget : null,
            ),
            const SizedBox(height: 16),
            AmountField(
              controller: _amount,
              label: l10n.budgetAmount,
              currency: widget.currency,
              helperText: l10n.budgetAppliesFromNow,
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _rollover,
              title: Text(l10n.budgetRollover),
              subtitle: Text(l10n.budgetRolloverHelp),
              onChanged: (value) => setState(() => _rollover = value),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy || target == null ? null : _save,
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every expense, or a visible non-system category of the space.
class _TargetPicker extends ConsumerWidget {
  const new({required this.spaceId, required this.scrollController});

  final String spaceId;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final categories = (ref.watch(categoriesProvider).value ?? []).where(
      (category) => category.spaceId == spaceId && !category.isSystem,
    );
    final tree = CategoryTree(categories);
    void pick(_Target target) => Navigator.of(context).pop(target);
    return ListView(
      controller: scrollController,
      children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.functions)),
          title: Text(l10n.budgetTotal),
          onTap: () => pick(const _Total()),
        ),
        const Divider(),
        for (final node in tree.nodes) ...[
          ListTile(
            leading: CategoryAvatar(category: node.category),
            title: Text(categoryName(l10n, node.category)),
            onTap: () => pick(_OfCategory(node.category.id)),
          ),
          for (final child in node.children)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 56, right: 16),
              leading: CategoryAvatar(category: child, radius: 16),
              title: Text(categoryName(l10n, child)),
              onTap: () => pick(_OfCategory(child.id)),
            ),
        ],
      ],
    );
  }
}
