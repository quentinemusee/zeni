import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/edited_item.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Sets the amount to put aside every month.
class SavingsGoalPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(currentBudgetOverviewProvider).value;
    final main = ref.watch(mainCurrencyProvider);
    return EditedItem(
      loaded: overview != null,
      item: overview == null ? null : (goal: overview.monthlyGoal),
      builder: (context, item) => _SavingsGoalForm(
        goal: item.goal,
        currency: item.goal?.target.currency ?? main,
      ),
    );
  }
}

class _SavingsGoalForm extends ConsumerStatefulWidget {
  const new({required this.goal, required this.currency});

  final SavingsGoalProgress? goal;
  final Currency currency;

  @override
  ConsumerState<_SavingsGoalForm> createState() => _SavingsGoalFormState();
}

class _SavingsGoalFormState extends ConsumerState<_SavingsGoalForm> {
  final _formKey = GlobalKey<FormState>();
  final _target = TextEditingController();
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final goal = widget.goal;
    if (!_initialized && goal != null) {
      _target.text = goal.target.toInputString(
        decimalSeparator: decimalSeparatorOf(context),
      );
    }
    _initialized = true;
  }

  @override
  void dispose() {
    _target.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final saved = await ref
        .read(budgetsControllerProvider.notifier)
        .setMonthlySavingsGoal(Money.tryParse(_target.text, widget.currency)!);
    if (saved && mounted) closePage(context);
  }

  Future<void> _delete() async {
    final goal = widget.goal!;
    if (!await confirmDelete(context, context.l10n.savingsGoalDeleteConfirm)) {
      return;
    }
    final deleted = await ref
        .read(budgetsControllerProvider.notifier)
        .deleteSavingsGoal(goal.goalId);
    if (deleted && mounted) closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(budgetsControllerProvider).isLoading;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.savingsGoalTitle),
        actions: [
          if (widget.goal != null)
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
            AmountField(
              controller: _target,
              label: l10n.savingsGoalTarget,
              currency: widget.currency,
              helperText: l10n.savingsGoalHelp,
            ),
            const SizedBox(height: 24),
            SaveButton(onPressed: busy ? null : _save),
          ],
        ),
      ),
    );
  }
}
