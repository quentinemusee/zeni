import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/edited_item.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/budgets/domain/entities/budget_progress.dart';
import 'package:zeni/features/budgets/domain/entities/spending_month.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/budgets/presentation/budget_spending.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Creates a budget, or edits the one with [budgetId] as it is in the current
/// month: a change never touches the months before.
class BudgetPage extends ConsumerWidget {
  /// Creates the page.
  const new({this.budgetId, this.categoryId, super.key});

  /// The budget to edit; null to create one.
  final String? budgetId;

  /// The category a new budget limits; null to let the user choose.
  final String? categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(currentBudgetOverviewProvider).value;
    if (budgetId == null) {
      return _BudgetForm(
        categoryId: categoryId,
        currency: ref.watch(mainCurrencyProvider),
      );
    }
    return EditedItem(
      loaded: overview != null,
      item: overview?.budgets.where((b) => b.budgetId == budgetId).firstOrNull,
      builder: (context, budget) =>
          _BudgetForm(budget: budget, currency: budget.amount.currency),
    );
  }
}

/// What a budget limits: a category, or every expense.
sealed class _Target {
  const new();

  /// The category, `null` for every expense.
  String? get categoryId;
}

final class _Total extends _Target {
  const new();

  @override
  String? get categoryId => null;
}

final class _OfCategory extends _Target {
  const new(this.categoryId);

  @override
  final String categoryId;
}

class _BudgetForm extends ConsumerStatefulWidget {
  const new({required this.currency, this.budget, this.categoryId});

  final BudgetProgress? budget;
  final String? categoryId;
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
    _target = switch (budget?.categoryId ?? widget.categoryId) {
      final id? => _OfCategory(id),
      null => budget == null ? null : const _Total(),
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final budget = widget.budget;
    if (!_amountInitialized && budget != null) _setAmount(budget.amount);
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
    final l10n = context.l10n;
    // What is limited already says how much.
    Widget? limit(_Target target) => switch (_limitOf(target)) {
      final budget? => Text(context.shortMoney(budget.amount)),
      null => null,
    };
    final picked = await showCategories<_Target>(
      context,
      spaceId: space.id,
      withSystem: false,
      onPick: _OfCategory.new,
      trailing: (id) => limit(_OfCategory(id)),
      first: Builder(
        builder: (context) => ListTile(
          leading: const CircleAvatar(child: Icon(Icons.functions)),
          title: Text(l10n.budgetTotal),
          trailing: limit(const _Total()),
          onTap: () => Navigator.of(context).pop(const _Total()),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    // Saving would replace the limit already there: start from it.
    final current = _limitOf(picked);
    setState(() {
      _target = picked;
      if (current != null) {
        _setAmount(current.amount);
        _rollover = current.rollover;
      }
    });
  }

  BudgetProgress? _limitOf(_Target target) => ref
      .read(currentBudgetOverviewProvider)
      .value
      ?.budgets
      .where((budget) => budget.categoryId == target.categoryId)
      .firstOrNull;

  void _setAmount(Money amount) => _amount.text = amount.toInputString(
    decimalSeparator: decimalSeparatorOf(context),
  );

  Future<void> _save() async {
    final target = _target;
    if (!(_formKey.currentState?.validate() ?? false) || target == null) {
      return;
    }
    final controller = ref.read(budgetsControllerProvider.notifier);
    final budget = widget.budget;
    var saved = await controller.setBudget(
      categoryId: target.categoryId,
      amount: Money.tryParse(_amount.text, widget.currency)!,
      rollover: _rollover,
    );
    // A limit that changes category: the new one is set, the old one goes.
    if (saved && budget != null && budget.categoryId != target.categoryId) {
      saved = await controller.deleteBudget(budget.budgetId);
    }
    if (saved && mounted) {
      notifyAgreement(context, ref);
      closePage(context);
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
      closePage(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(budgetsControllerProvider).isLoading;
    final categories = ref.watch(categoriesByIdProvider);
    final target = _target;
    final category = categories[target?.categoryId];
    final usual = target == null
        ? null
        : SpendingMonth.usual(
            ref.watch(
              spendingMonthsProvider(target.categoryId, widget.currency),
            ),
          );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.budget == null ? l10n.budgetCreateLimit : l10n.budgetEdit,
        ),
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
          padding: const EdgeInsets.all(16).aboveNavigationBar(context),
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
              subtitle: target == null ? null : Text(l10n.budgetCategory),
              trailing: const Icon(Icons.chevron_right),
              onTap: _pickTarget,
            ),
            const SizedBox(height: 16),
            AmountField(
              controller: _amount,
              label: l10n.budgetAmount,
              currency: widget.currency,
              helperText: l10n.budgetAppliesFromNow,
            ),
            if (usual != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ActionChip(
                    avatar: const Icon(Icons.history),
                    label: Text(
                      l10n.budgetUsual(
                        l10n.formatRoundMoney(Money(usual, widget.currency)),
                      ),
                    ),
                    onPressed: () => _setAmount(
                      Money((usual / 100).round() * 100, widget.currency),
                    ),
                  ),
                ),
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
            SaveButton(onPressed: busy || target == null ? null : _save),
          ],
        ),
      ),
    );
  }
}
