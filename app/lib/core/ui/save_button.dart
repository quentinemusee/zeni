import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';

/// The button that ends a form. It tells that the server works on it: people
/// go back from a button that only turns grey. A second tap sends nothing.
class SaveButton extends StatefulWidget {
  /// Creates the button.
  const new({required this.onPressed, this.label, this.busyLabel, super.key});

  /// Saves what the form holds; `null` while something is missing.
  final Future<void> Function()? onPressed;

  /// What the button does, « Save » by default.
  final String? label;

  /// What it says while the server works on it, « Saving » by default.
  final String? busyLabel;

  @override
  State<SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<SaveButton> {
  bool _isSaving = false;

  Future<void> _save() async {
    // Two taps may come before the next frame.
    if (_isSaving) return;
    setState(() => _isSaving = true);
    await widget.onPressed?.call();
    if (mounted) setState(() => _isSaving = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FilledButton(
      style: _isSaving
          // As pale as a button that cannot be used, it would not be read.
          ? FilledButton.styleFrom(
              disabledForegroundColor: Theme.of(context).colorScheme.onSurface,
            )
          : null,
      onPressed: _isSaving || widget.onPressed == null
          ? null
          : () => unawaited(_save()),
      child: _isSaving
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                Flexible(child: Text(widget.busyLabel ?? l10n.saving)),
              ],
            )
          : Text(widget.label ?? l10n.save),
    );
  }
}
