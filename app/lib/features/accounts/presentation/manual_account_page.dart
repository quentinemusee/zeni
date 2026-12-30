import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/edited_item.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/choose_one.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Creates a manual account, or edits the one with [accountId]; gives the id
/// of the account back once it is saved.
class ManualAccountPage extends ConsumerWidget {
  const new({this.accountId, super.key});

  /// The account to edit; null to create one.
  final String? accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (accountId == null) return const _ManualAccountForm();
    final accounts = ref.watch(accountsProvider).value;
    return EditedItem(
      loaded: accounts != null,
      item: accounts?.where((a) => a.id == accountId).firstOrNull,
      builder: (context, account) => _ManualAccountForm(account: account),
    );
  }
}

class _ManualAccountForm extends ConsumerStatefulWidget {
  const new({this.account});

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

  /// The currency chosen for a new account; the main one of the space until
  /// then.
  Currency? _chosen;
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
      _balance.text = account.balance.toInputString(
        decimalSeparator: decimalSeparatorOf(context),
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
    final space = ref.read(currentSpaceProvider).value;
    if (space == null) return;
    final currency = _currency(space);
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final changes = ref.read(lateChangesProvider.notifier);
    final saved = await ref
        .read(accountsControllerProvider.notifier)
        .saveManual(
          spaceId: widget.account?.spaceId ?? space.id,
          account: widget.account,
          name: _name.text,
          kind: _kind,
          balance: Money.tryParse(_balance.text, currency)!,
          institutionName: _institution.text,
        );
    if (saved == null) return;
    tellKept(messenger, l10n, changes, saved.made);
    if (mounted) closePage(context, saved.id);
  }

  /// The currency of the account: its own, which never changes, or for a new
  /// one the choice of the user, the main currency of [space] first.
  Currency _currency(Space? space) =>
      widget.account?.balance.currency ??
      _chosen ??
      space?.mainCurrency ??
      Currency.eur;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(accountsControllerProvider).isLoading;
    // Keeps the personal space loaded for _save.
    final space = ref.watch(currentSpaceProvider).value;
    final currency = _currency(space);
    // Without a connection the phone keeps a balance, and nothing else.
    final balanceOnly =
        widget.account != null && ReadOnly.keeping(context, 'balance');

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
          padding: const EdgeInsets.all(16).aboveNavigationBar(context),
          children: [
            if (balanceOnly)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 20),
                    const SizedBox(width: 12),
                    Expanded(child: Text(l10n.offlineBalanceOnly)),
                  ],
                ),
              ),
            TextFormField(
              controller: _name,
              enabled: !balanceOnly,
              decoration: InputDecoration(labelText: l10n.fieldName),
              textCapitalization: TextCapitalization.sentences,
              maxLength: 100,
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? l10n.fieldRequired : null,
            ),
            TextFormField(
              controller: _institution,
              enabled: !balanceOnly,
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
              onSelectionChanged: balanceOnly
                  ? null
                  : (selection) => setState(() => _kind = selection.single),
            ),
            const SizedBox(height: 24),
            if (widget.account == null) ...[
              // A page of its own rather than a menu: with large letters,
              // the end of a menu goes under the buttons of the phone.
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.fieldCurrency),
                subtitle: Text(currency.code),
                trailing: const Icon(Icons.expand_more),
                onTap: () async {
                  final chosen = await chooseOne(
                    context,
                    title: l10n.fieldCurrency,
                    options: offeredCurrencies(
                      space?.mainCurrency ?? Currency.eur,
                    ),
                    current: currency,
                    label: (offered) => offered.code,
                  );
                  if (chosen != null && mounted) {
                    setState(() => _chosen = chosen);
                  }
                },
              ),
              const SizedBox(height: 16),
            ],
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
            SaveButton(onPressed: busy ? null : _save),
          ],
        ),
      ),
    );
  }
}
