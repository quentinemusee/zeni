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
import 'package:zeni/features/provisions/domain/entities/provision_frequency.dart';
import 'package:zeni/features/provisions/domain/usecases/provision_changes.dart';
import 'package:zeni/features/provisions/presentation/past_payment_picker.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_picker.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The label of [frequency].
String frequencyLabel(AppLocalizations l10n, ProvisionFrequency frequency) =>
    switch (frequency) {
      ProvisionFrequency.monthly => l10n.frequencyMonthly,
      ProvisionFrequency.twoMonths => l10n.frequencyTwoMonths,
      ProvisionFrequency.quarterly => l10n.frequencyQuarterly,
      ProvisionFrequency.halfYearly => l10n.frequencyHalfYearly,
      ProvisionFrequency.yearly => l10n.frequencyYearly,
    };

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
  late ProvisionFrequency _frequency;
  DueDate? _anchor;
  String? _categoryId;
  AccountTransaction? _source;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    final provision = widget.provision;
    _name = TextEditingController(text: provision?.name);
    final dueDates = provision?.dueDates ?? const <DueDate>[];
    _frequency = ProvisionFrequency.of(dueDates) ?? ProvisionFrequency.yearly;
    _anchor = dueDates.isEmpty
        ? null
        : dueDates.reduce((a, b) => b.day > a.day ? b : a);
    _categoryId = provision?.categoryId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provision = widget.provision;
    if (!_initialized && provision != null) {
      _setAmount(provision.amount);
    }
    _initialized = true;
  }

  void _setAmount(Money amount) => _amount.text = amount.toInputString(
    decimalSeparator: decimalSeparatorOf(context),
  );

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickSource(String spaceId) async {
    final picked = await pickPastPayment(context, spaceId);
    if (picked == null || !mounted) return;
    final category = ref.read(categoriesByIdProvider)[picked.categoryId];
    setState(() {
      _source = picked;
      _anchor = DueDate.of(picked.bookedAt);
      _setAmount(-picked.amount);
      if (_name.text.trim().isEmpty) {
        final label = (picked.counterparty ?? picked.rawLabel).trim();
        _name.text = label.length > provisionNameMaxLength
            ? label.substring(0, provisionNameMaxLength)
            : label;
      }
      if (category != null && category.systemKind == null) {
        _categoryId = category.id;
      }
    });
  }

  Future<void> _pickDate() async {
    final now = ref.read(clockProvider);
    final anchor = _anchor;
    final picked = await showDatePicker(
      context: context,
      initialDate: anchor?.inYear(now.year) ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2, 12, 31),
    );
    if (picked != null) setState(() => _anchor = DueDate.of(picked));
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
    final anchor = _anchor;
    if (!(_formKey.currentState?.validate() ?? false) || anchor == null) {
      return;
    }
    final saved = await ref
        .read(provisionsControllerProvider.notifier)
        .save(
          provisionId: widget.provision?.id,
          name: _name.text,
          amount: Money.tryParse(_amount.text, widget.currency)!,
          categoryId: _categoryId,
          dueDates: _frequency.dueDates(anchor),
          sourceTransactionId: _source?.id,
        );
    if (saved && mounted) {
      notifyAgreement(context, ref);
      Navigator.of(context).maybePop();
    }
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
    if (deleted && mounted) {
      notifyAgreement(context, ref);
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(provisionsControllerProvider).isLoading;
    final space = ref.watch(currentSpaceProvider).value;
    final category = ref.watch(categoriesByIdProvider)[_categoryId];
    final source = _source;
    final signature = widget.provision?.signature;
    final anchor = _anchor;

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
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(
                source != null
                    ? '${source.counterparty ?? source.rawLabel} · '
                          '${l10n.formatMoney(source.amount)}'
                    : signature ?? l10n.provisionSourceNone,
              ),
              subtitle: Text(
                source != null
                    ? l10n.formatDate(source.bookedAt)
                    : l10n.provisionSourceHelp,
              ),
              trailing: const Icon(Icons.search),
              onTap: space == null ? null : () => _pickSource(space.id),
            ),
            const SizedBox(height: 8),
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
            const SizedBox(height: 16),
            DropdownButtonFormField<ProvisionFrequency>(
              initialValue: _frequency,
              decoration: InputDecoration(labelText: l10n.provisionFrequency),
              items: [
                for (final frequency in ProvisionFrequency.values)
                  DropdownMenuItem(
                    value: frequency,
                    child: Text(frequencyLabel(l10n, frequency)),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _frequency = value ?? _frequency),
            ),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(
                anchor == null
                    ? l10n.provisionChooseDate
                    : l10n.formatDayOfYear(anchor.month, anchor.day),
              ),
              subtitle: Text(l10n.provisionDueDate),
              onTap: _pickDate,
            ),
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
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy || anchor == null ? null : _save,
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }
}
