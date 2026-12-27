import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/edited_item.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/domain/entities/savings_goal_progress.dart';
import 'package:zeni/features/budgets/domain/usecases/budget_changes.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Creates a project, or edits the one with [projectId].
class ProjectPage extends ConsumerWidget {
  /// Creates the page.
  const new({this.projectId, super.key});

  /// The project to edit; null to create one.
  final String? projectId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(currentBudgetOverviewProvider).value;
    final currency = overview?.summaries.firstOrNull?.currency ?? Currency.eur;
    if (projectId == null) return _ProjectForm(defaultCurrency: currency);
    return EditedItem(
      loaded: overview != null,
      item: overview?.projects.where((p) => p.goalId == projectId).firstOrNull,
      builder: (context, project) =>
          _ProjectForm(project: project, defaultCurrency: currency),
    );
  }
}

class _ProjectForm extends ConsumerStatefulWidget {
  const new({required this.defaultCurrency, this.project});

  final SavingsGoalProgress? project;
  final Currency defaultCurrency;

  @override
  ConsumerState<_ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends ConsumerState<_ProjectForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  final _target = TextEditingController();
  final _saved = TextEditingController();
  DateTime? _dueOn;
  String? _accountId;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    _name = TextEditingController(text: project?.name);
    _dueOn = project?.dueOn;
    _accountId = project?.accountId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final project = widget.project;
    if (!_initialized) {
      final separator = decimalSeparatorOf(context);
      if (project != null) {
        _target.text = project.target.toInputString(
          decimalSeparator: separator,
        );
      }
      _saved.text = project == null || project.accountId != null
          ? Money.zero(widget.defaultCurrency)
                .toInputString(decimalSeparator: separator)
          : project.saved.toInputString(decimalSeparator: separator);
    }
    _initialized = true;
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _saved.dispose();
    super.dispose();
  }

  Currency _currency(List<Account> accounts) =>
      accounts
          .where((account) => account.id == _accountId)
          .firstOrNull
          ?.balance
          .currency ??
      widget.project?.target.currency ??
      widget.defaultCurrency;

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueOn ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 50),
    );
    if (picked != null) setState(() => _dueOn = picked);
  }

  Future<void> _save(Currency currency) async {
    final dueOn = _dueOn;
    if (!(_formKey.currentState?.validate() ?? false) || dueOn == null) {
      return;
    }
    final saved = await ref
        .read(budgetsControllerProvider.notifier)
        .saveProject(
          projectId: widget.project?.goalId,
          name: _name.text,
          target: Money.tryParse(_target.text, currency)!,
          dueOn: dueOn,
          accountId: _accountId,
          saved: _accountId == null
              ? Money.tryParse(_saved.text, currency)!
              : Money.zero(currency),
        );
    if (saved && mounted) closePage(context);
  }

  Future<void> _delete() async {
    final project = widget.project!;
    if (!await confirmDelete(
      context,
      context.l10n.projectDeleteConfirm(project.name ?? ''),
    )) {
      return;
    }
    final deleted = await ref
        .read(budgetsControllerProvider.notifier)
        .deleteSavingsGoal(project.goalId);
    if (deleted && mounted) closePage(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(budgetsControllerProvider).isLoading;
    final space = ref.watch(currentSpaceProvider).value;
    final accounts = [
      for (final account in ref.watch(accountsProvider).value ?? <Account>[])
        if (account.spaceId == space?.id &&
            account.kind != AccountKind.checking)
          account,
    ];
    final currency = _currency(accounts);
    final dueOn = _dueOn;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.projectTitle),
        actions: [
          if (widget.project != null)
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
            TextFormField(
              controller: _name,
              decoration: InputDecoration(labelText: l10n.fieldName),
              textCapitalization: TextCapitalization.sentences,
              maxLength: projectNameMaxLength,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? l10n.fieldRequired : null,
            ),
            AmountField(
              controller: _target,
              label: l10n.projectTarget,
              currency: currency,
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(
                dueOn == null ? l10n.projectChooseDate : l10n.formatDate(dueOn),
              ),
              subtitle: Text(l10n.projectDueOn),
              onTap: _pickDate,
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _accountId,
              decoration: InputDecoration(labelText: l10n.projectAccount),
              items: [
                DropdownMenuItem(child: Text(l10n.projectNoAccount)),
                for (final account in accounts)
                  DropdownMenuItem(
                    value: account.id,
                    child: Text(account.name),
                  ),
              ],
              onChanged: (value) => setState(() => _accountId = value),
            ),
            if (_accountId == null) ...[
              const SizedBox(height: 16),
              AmountField(
                controller: _saved,
                label: l10n.projectSaved,
                currency: currency,
                allowZero: true,
              ),
            ],
            const SizedBox(height: 24),
            SaveButton(
              onPressed: busy || dueOn == null ? null : () => _save(currency),
            ),
          ],
        ),
      ),
    );
  }
}
