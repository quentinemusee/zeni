import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';

/// The decimal separator users type in the current locale.
String decimalSeparatorOf(BuildContext context) =>
    context.l10n.localeName.startsWith('fr') ? ',' : '.';

/// A field for an amount of [currency]; [allowZero] accepts 0, otherwise
/// the amount must be positive.
class AmountField extends StatelessWidget {
  /// Creates the field.
  const new({
    required this.controller,
    required this.label,
    required this.currency,
    this.allowZero = false,
    this.helperText,
    super.key,
  });

  /// Holds the typed text.
  final TextEditingController controller;

  /// The field label.
  final String label;

  /// The currency of the amount.
  final Currency currency;

  /// Whether 0 is accepted.
  final bool allowZero;

  /// Shown under the field.
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return TextFormField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        suffixText: currency.code,
        helperText: helperText,
        helperMaxLines: 3,
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: (value) {
        final amount = Money.tryParse(value ?? '', currency);
        if (amount == null ||
            amount.cents < 0 ||
            (!allowZero && amount.cents == 0)) {
          return allowZero ? l10n.fieldInvalidAmount : l10n.amountPositive;
        }
        return null;
      },
    );
  }
}

/// Asks the user to confirm [message]; true when confirmed.
Future<bool> confirmDelete(BuildContext context, String message) async {
  final l10n = context.l10n;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.delete),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
