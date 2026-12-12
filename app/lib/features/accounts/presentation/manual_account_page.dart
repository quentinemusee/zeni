import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Creates a manual account, or edits the one with [accountId].
class ManualAccountPage extends ConsumerWidget {
  const new({this.accountId, super.key});

  /// The account to edit; null to create one.
  final String? accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    if (accountId != null && !accounts.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final account = accountId == null
        ? null
        : accounts.value!.where((a) => a.id == accountId).firstOrNull;
    return _ManualAccountForm(key: ValueKey(account?.id), account: account);
  }
}

class _ManualAccountForm extends ConsumerStatefulWidget {
  const new({required this.account, super.key});

  final Account? account;

  @override
  ConsumerState<_ManualAccountForm> createState() => _ManualAccountFormState();
}

class _ManualAccountFormState extends ConsumerState<_ManualAccountForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _institution;
  late final TextEditingController _balance;
  late AccountKind _kind;
  bool _balanceInitialized = false;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _name = TextEditingController(text: account?.name);
    _institution = TextEditingController(text: account?.institutionName);
    _balance = TextEditingController();
    _kind = account?.kind ?? AccountKind.savings;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final account = widget.account;
    if (!_balanceInitialized && account != null) {
      final separator = context.l10n.localeName.startsWith('fr') ? ',' : '.';
      _balance.text = account.balance.toInputString(
        decimalSeparator: separator,
      );
    }
    _balanceInitialized = true;
  }

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final space = ref.read(personalSpaceProvider).value;
    if (space == null) return;
    final currency = widget.account?.balance.currency ?? Currency.eur;
    final saved = await ref
        .read(accountsControllerProvider.notifier)
        .saveManual(
          spaceId: widget.account?.spaceId ?? space.id,
          accountId: widget.account?.id,
          name: _name.text,
          kind: _kind,
          balance: Money.tryParse(_balance.text, currency)!,
          institutionName: _institution.text,
        );
    if (saved && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(accountsControllerProvider).isLoading;
    // Keeps the personal space loaded for _save.
    ref.watch(personalSpaceProvider);
    final currency = widget.account?.balance.currency ?? Currency.eur;

    ref.listen(accountsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.account == null
              ? l10n.manualAccountNewTitle
              : l10n.manualAccountEditTitle,
        ),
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
              maxLength: 100,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? l10n.fieldRequired : null,
            ),
            TextFormField(
              controller: _institution,
              decoration: InputDecoration(labelText: l10n.fieldInstitution),
              maxLength: 100,
            ),
            const SizedBox(height: 8),
            Text(l10n.fieldKind, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<AccountKind>(
              segments: [
                for (final kind in AccountKind.values)
                  ButtonSegment(
                    value: kind,
                    icon: Icon(kind.icon),
                    label: Text(kind.label(l10n)),
                  ),
              ],
              selected: {_kind},
              onSelectionChanged: (selection) =>
                  setState(() => _kind = selection.single),
            ),
            const SizedBox(height: 24),
            TextFormField(
              controller: _balance,
              decoration: InputDecoration(
                labelText: l10n.fieldBalance,
                suffixText: currency.code,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              validator: (value) =>
                  Money.tryParse(value ?? '', currency) == null
                  ? l10n.fieldInvalidAmount
                  : null,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy ? null : _save,
              child: Text(l10n.save),
            ),
          ],
        ),
      ),
    );
  }
}
