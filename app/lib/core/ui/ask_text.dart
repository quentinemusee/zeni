import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/read_only.dart';

/// Asks for a text to save, `null` when the user gives up; never empty.
///
/// The [action] button (« Save » by default) waits for something to be typed.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String? initial,
  String? action,
  int? maxLength,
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
  });

  final String title;
  final String label;
  final String? initial;
  final String? action;
  final int? maxLength;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final TextEditingController _text;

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

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final text = _text.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: widget.maxLength,
        decoration: InputDecoration(labelText: widget.label),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: text.isEmpty
              ? null
              : () => Navigator.of(context).pop(text),
          child: Text(widget.action ?? l10n.save),
        ),
      ],
    );
  }
}
