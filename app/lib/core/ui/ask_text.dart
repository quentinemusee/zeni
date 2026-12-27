import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/read_only.dart';

/// Asks for a text to save, `null` when the user gives up; never empty.
///
/// The [action] button (« Save » by default) waits for something to be typed,
/// then tells what [check] finds wrong with it, if anything. For a number,
/// give its [keyboard] and what follows it, its [unit].
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String? initial,
  String? action,
  int? maxLength,
  TextInputType? keyboard,
  String? unit,
  String? Function(String text)? check,
}) async => ReadOnly.refuses(context)
    ? null
    : await showDialog<String>(
        context: context,
        builder: (_) => _TextDialog(
          title: title,
          label: label,
          initial: initial,
          action: action,
          maxLength: maxLength,
          keyboard: keyboard,
          unit: unit,
          check: check,
        ),
      );

/// Owns its controller: the dialog still shows its text while it leaves.
class _TextDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.label,
    this.initial,
    this.action,
    this.maxLength,
    this.keyboard,
    this.unit,
    this.check,
  });

  final String title;
  final String label;
  final String? initial;
  final String? action;
  final int? maxLength;
  final TextInputType? keyboard;
  final String? unit;
  final String? Function(String text)? check;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _text;

  /// What is wrong with the text the user wanted to save.
  String? _error;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final text = _text.text.trim();
    final error = widget.check?.call(text);
    if (error == null) return Navigator.of(context).pop(text);
    setState(() => _error = error);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isEmpty = _text.text.trim().isEmpty;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: widget.maxLength,
        keyboardType: widget.keyboard,
        decoration: InputDecoration(
          labelText: widget.label,
          suffixText: widget.unit,
          errorText: _error,
        ),
        onChanged: (_) => setState(() => _error = null),
        onSubmitted: isEmpty ? null : (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: isEmpty ? null : _save,
          child: Text(widget.action ?? l10n.save),
        ),
      ],
    );
  }
}
