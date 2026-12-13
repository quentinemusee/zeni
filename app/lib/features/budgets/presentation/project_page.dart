import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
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
    final overview = ref.watch(budgetOverviewProvider).value;
    final project = projectId == null
        ? null
        : overview?.projects.where((p) => p.goalId == projectId).firstOrNull;
    if (projectId != null && project == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return _ProjectForm(
      key: ValueKey(project?.goalId),
      project: project,
      defaultCurrency:
          overview?.summaries.firstOrNull?.currency ?? Currency.eur,
    );
  }
}

class _ProjectForm extends ConsumerStatefulWidget {
  const new({required this.project, required this.defaultCurrency, super.key});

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
    if (saved && mounted) Navigator.of(context).maybePop();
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
    if (deleted && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(budgetsControllerProvider).isLoading;
    final space = ref.watch(personalSpaceProvider).value;
    final accounts = [
      for (final account in ref.watch(accountsProvider).value ?? <Account>[])
        if (account.spaceId == space?.id &&
            account.kind != AccountKind.checking)
          account,
    ];
    final currency = _currency(accounts);
    final dueOn = _dueOn;

    ref.listen(budgetsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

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
          padding: const EdgeInsets.all(16),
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
            FilledButton(
              onPressed: busy || dueOn == null ? null : () => _save(currency),
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }
}
