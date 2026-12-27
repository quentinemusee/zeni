import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/contributions/presentation/contributions_providers.dart';
import 'package:zeni/features/settings/presentation/settings_controller.dart';

/// Asks what the user earns a month, and who may see it. With [isShown], it
/// is about to serve a group: it starts as shown.
Future<void> showIncomeSheet(
  BuildContext context, {
  bool isShown = false,
}) async {
  if (ReadOnly.refuses(context)) return;
  await showSheet<void>(
    context,
    builder: (_) => _IncomeSheet(isShown: isShown),
  );
}

class _IncomeSheet extends ConsumerStatefulWidget {
  const new({required this.isShown});

  final bool isShown;

  @override
  ConsumerState<_IncomeSheet> createState() => _IncomeSheetState();
}

class _IncomeSheetState extends ConsumerState<_IncomeSheet> {
  final _form = GlobalKey<FormState>();
  final _income = TextEditingController();
  late bool _isShown;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final profile = ref.read(currentProfileProvider).value;
    _isShown = widget.isShown || (profile?.showsIncome ?? false);
    if (profile?.income case final income?) _fill(income);
    _income.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _income.dispose();
    super.dispose();
  }

  void _fill(Money income) => _income.text = income.toInputString(
    decimalSeparator: decimalSeparatorOf(context),
  );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    await _change(Money.tryParse(_income.text, Currency.eur));
  }

  Future<void> _change(Money? income) async {
    final saved = await ref
        .read(settingsControllerProvider.notifier)
        .changeIncome(income, isShown: _isShown);
    if (saved && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final busy = ref.watch(settingsControllerProvider).isLoading;
    final declared = ref.watch(currentProfileProvider).value?.income;
    final regular = ref.watch(regularIncomeProvider).value;
    return Form(
      key: _form,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l10n.incomeTitle, style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              l10n.incomeHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            AmountField(
              controller: _income,
              label: l10n.incomeLabel,
              currency: Currency.eur,
              allowZero: true,
            ),
            if (regular != null &&
                regular != Money.tryParse(_income.text, Currency.eur))
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ActionChip(
                    avatar: const Icon(Icons.auto_awesome_outlined),
                    label: Text(l10n.incomeSuggestion(context.money(regular))),
                    onPressed: () => _fill(regular),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.incomeShown),
              subtitle: Text(l10n.incomeShownHint),
              value: _isShown,
              onChanged: (isShown) => setState(() => _isShown = isShown),
            ),
            const SizedBox(height: 16),
            SaveButton(onPressed: busy ? null : _save),
            if (declared != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: busy ? null : () => unawaited(_change(null)),
                child: Text(l10n.incomeRemove),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The income of the user and who sees it, in one line.
String incomeText(BuildContext context, {Money? income, bool isShown = false}) {
  final l10n = context.l10n;
  if (income == null) return l10n.incomeUnknown;
  final amount = context.money(income);
  return isShown ? l10n.incomeForGroups(amount) : l10n.incomeForMe(amount);
}
