import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/presentation/amount_field.dart';
import 'package:zeni/features/shared_expenses/domain/entities/shared_expense.dart';
import 'package:zeni/features/shared_expenses/domain/usecases/expense_shares.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';

/// What [SharesSheet] returns: the shared amount, and the shares (null for
/// the space's split).
typedef SharesDraft = ({Money amount, List<ExpenseShare>? shares});

/// Asks how to divide [total] between the members of [spaceId]; with
/// [visibleTo], first says who will see the expense and lets the user share
/// a part of it.
Future<SharesDraft?> showSharesSheet(
  BuildContext context, {
  required String spaceId,
  required Money total,
  String? visibleTo,
  List<ExpenseShare>? shares,
}) => showModalBottomSheet<SharesDraft>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => SharesSheet(
    spaceId: spaceId,
    total: total,
    visibleTo: visibleTo,
    shares: shares,
  ),
);

/// The amount shared and how it is divided.
class SharesSheet extends ConsumerStatefulWidget {
  /// Creates the sheet.
  const new({
    required this.spaceId,
    required this.total,
    this.visibleTo,
    this.shares,
    super.key,
  });

  /// The space it is shared with.
  final String spaceId;

  /// The amount to share, or the most that can be.
  final Money total;

  /// The name of the space, when sharing: the amount can then be changed.
  final String? visibleTo;

  /// The current free shares, if any.
  final List<ExpenseShare>? shares;

  @override
  ConsumerState<SharesSheet> createState() => _SharesSheetState();
}

class _SharesSheetState extends ConsumerState<SharesSheet> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  final _parts = <String, TextEditingController>{};
  late bool _custom = widget.shares != null;
  String? _error;

  int get _sign => widget.total.isNegative ? -1 : 1;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_amount.text.isEmpty) {
      _amount.text = Money(
        widget.total.cents.abs(),
        widget.total.currency,
      ).toInputString(decimalSeparator: decimalSeparatorOf(context));
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    for (final controller in _parts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _part(String userId) => _parts.putIfAbsent(userId, () {
    final share = widget.shares?.where((s) => s.userId == userId).firstOrNull;
    return TextEditingController(
      text: Money(
        share?.amount.cents.abs() ?? 0,
        widget.total.currency,
      ).toInputString(decimalSeparator: decimalSeparatorOf(context)),
    );
  });

  Money? _signed(String text) {
    final money = Money.tryParse(text, widget.total.currency);
    if (money == null || money.isNegative) return null;
    return Money(money.cents * _sign, money.currency);
  }

  void _submit(List<String> members) {
    if (!(_form.currentState?.validate() ?? false)) return;
    final amount = _signed(_amount.text)!;
    if (!_custom) {
      Navigator.of(context).pop((amount: amount, shares: null));
      return;
    }
    final shares = [
      for (final userId in members)
        (
          userId: userId,
          amount: _signed(_part(userId).text) ?? Money.zero(amount.currency),
        ),
    ];
    if (!sharesAddUp(amount, shares)) {
      setState(
        () => _error = context.l10n.sharedExpenseSharesInvalid(
          context.l10n.formatMoney(amount),
        ),
      );
      return;
    }
    Navigator.of(context).pop((amount: amount, shares: shares));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final me = ref.watch(authUserIdProvider).value;
    final members =
        ref.watch(spaceMembersProvider(widget.spaceId)).value ?? const [];
    final currency = widget.total.currency;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.visibleTo case final space?) ...[
                  Text(l10n.sharedExpenseVisibleTo(space)),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _amount,
                    decoration: InputDecoration(
                      labelText: l10n.sharedExpenseAmount,
                      suffixText: currency.code,
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (value) {
                      final amount = _signed(value ?? '');
                      return amount == null ||
                              amount.isZero ||
                              amount.cents.abs() > widget.total.cents.abs()
                          ? l10n.sharedExpenseAmountInvalid
                          : null;
                    },
                  ),
                ] else
                  Text(
                    l10n.formatMoney(widget.total),
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 16),
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: false,
                      label: Text(l10n.sharedExpenseDefaultSplit),
                    ),
                    ButtonSegment(
                      value: true,
                      label: Text(l10n.sharedExpenseCustomSplit),
                    ),
                  ],
                  selected: {_custom},
                  onSelectionChanged: (selected) => setState(() {
                    _custom = selected.single;
                    _error = null;
                  }),
                ),
                if (_custom)
                  for (final member in members)
                    AmountField(
                      controller: _part(member.userId),
                      label: member.userId == me
                          ? l10n.spaceYou(member.displayName)
                          : member.displayName,
                      currency: currency,
                      allowZero: true,
                    ),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: members.isEmpty
                      ? null
                      : () => _submit([for (final m in members) m.userId]),
                  child: Text(
                    widget.visibleTo == null
                        ? l10n.save
                        : l10n.sharedExpenseShare,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
