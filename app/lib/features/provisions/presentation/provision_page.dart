import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/usecases/provision_changes.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Creates a provision, or edits the one with [provisionId].
class ProvisionPage extends ConsumerWidget {
  /// Creates the page.
  const new({this.provisionId, super.key});

  /// The provision to edit; null to create one.
  final String? provisionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provisions = ref.watch(provisionsProvider).value;
    final provision = provisionId == null
        ? null
        : provisions?.where((p) => p.id == provisionId).firstOrNull;
    if (provisionId != null && provision == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final currency =
        provision?.amount.currency ??
        provisions?.firstOrNull?.amount.currency ??
        Currency.eur;
    return _ProvisionForm(
      key: ValueKey(provision?.id),
      provision: provision,
      currency: currency,
    );
  }
}

class _ProvisionForm extends ConsumerStatefulWidget {
  const new({required this.provision, required this.currency, super.key});

  final Provision? provision;
  final Currency currency;

  @override
  ConsumerState<_ProvisionForm> createState() => _ProvisionFormState();
}

class _ProvisionFormState extends ConsumerState<_ProvisionForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  final _amount = TextEditingController();
  late final TextEditingController _pattern;
  late final TextEditingController _tolerance;
  late List<DueDate> _dueDates;
  String? _categoryId;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    final provision = widget.provision;
    _name = TextEditingController(text: provision?.name);
    _pattern = TextEditingController(text: provision?.matchPattern);
    _tolerance = TextEditingController(
      text:
          '${provision?.tolerancePercent ?? Provision.defaultTolerancePercent}',
    );
    _dueDates = [...?provision?.dueDates];
    _categoryId = provision?.categoryId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provision = widget.provision;
    if (!_initialized && provision != null) {
      _amount.text = provision.amount.toInputString(
        decimalSeparator: decimalSeparatorOf(context),
      );
    }
    _initialized = true;
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _pattern.dispose();
    _tolerance.dispose();
    super.dispose();
  }

  bool get _monthsDistinct =>
      {for (final date in _dueDates) date.month}.length == _dueDates.length;

  Future<void> _addDueDate() async {
    final now = ref.read(clockProvider);
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked == null) return;
    setState(() => _dueDates = [..._dueDates, DueDate.of(picked)]..sort());
  }

  Future<void> _pickCategory(String spaceId) async {
    final picked = await pickCategory(
      context,
      spaceId,
      selectedId: _categoryId,
    );
    if (picked == null || !mounted) return;
    final category = ref.read(categoriesByIdProvider)[picked];
    if (category?.systemKind != null) {
      showMessage(context, context.l10n.failureInvalidInput);
      return;
    }
    setState(() => _categoryId = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false) ||
        _dueDates.isEmpty ||
        !_monthsDistinct) {
      return;
    }
    final saved = await ref
        .read(provisionsControllerProvider.notifier)
        .save(
          provisionId: widget.provision?.id,
          name: _name.text,
          amount: Money.tryParse(_amount.text, widget.currency)!,
          categoryId: _categoryId,
          dueDates: _dueDates,
          matchPattern: _pattern.text,
          tolerancePercent: int.parse(_tolerance.text.trim()),
        );
    if (saved && mounted) Navigator.of(context).maybePop();
  }

  Future<void> _delete() async {
    final provision = widget.provision!;
    if (!await confirmDelete(
      context,
      context.l10n.provisionDeleteConfirm(provision.name),
    )) {
      return;
    }
    final deleted = await ref
        .read(provisionsControllerProvider.notifier)
        .delete(provision.id);
    if (deleted && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final busy = ref.watch(provisionsControllerProvider).isLoading;
    final space = ref.watch(personalSpaceProvider).value;
    final category = ref.watch(categoriesByIdProvider)[_categoryId];

    ref.listen(provisionsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.provisionTitle),
        actions: [
          if (widget.provision != null)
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
              maxLength: provisionNameMaxLength,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? l10n.fieldRequired : null,
            ),
            AmountField(
              controller: _amount,
              label: l10n.provisionAmount,
              currency: widget.currency,
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CategoryAvatar(category: category),
              title: Text(l10n.provisionCategory),
              subtitle: Text(
                category == null
                    ? l10n.provisionNoCategory
                    : categoryName(l10n, category),
              ),
              trailing: _categoryId == null
                  ? const Icon(Icons.edit_outlined)
                  : IconButton(
                      tooltip: l10n.provisionNoCategory,
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _categoryId = null),
                    ),
              onTap: space == null ? null : () => _pickCategory(space.id),
            ),
            const SizedBox(height: 8),
            Text(l10n.provisionDueDates, style: theme.textTheme.titleSmall),
            Wrap(
              spacing: 8,
              children: [
                for (final date in _dueDates)
                  InputChip(
                    label: Text(l10n.formatDayOfYear(date.month, date.day)),
                    onDeleted: () => setState(
                      () => _dueDates = [..._dueDates]..remove(date),
                    ),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add),
                  label: Text(l10n.provisionAddDueDate),
                  onPressed: _addDueDate,
                ),
              ],
            ),
            if (!_monthsDistinct)
              Text(
                l10n.provisionOneDuePerMonth,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _pattern,
              decoration: InputDecoration(
                labelText: l10n.provisionPattern,
                helperText: l10n.provisionPatternHelp,
                helperMaxLines: 3,
              ),
              textCapitalization: TextCapitalization.characters,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _tolerance,
              decoration: InputDecoration(labelText: l10n.provisionTolerance),
              keyboardType: TextInputType.number,
              validator: (value) {
                final percent = int.tryParse((value ?? '').trim());
                return percent == null || percent < 0 || percent > 100
                    ? l10n.fieldInvalidPercent
                    : null;
              },
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy || _dueDates.isEmpty || !_monthsDistinct
                  ? null
                  : _save,
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }
}
