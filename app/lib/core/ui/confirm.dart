import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/read_only.dart';

/// Asks the user to confirm the change that [message] describes with the
/// [action] button.
///
/// For what cannot be undone only: prefer a way back to a question.
Future<bool> confirmAction(
  BuildContext context,
  String message,
  String action,
) async =>
    !ReadOnly.refuses(context) &&
    (await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(context.l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false);

/// Asks the user to confirm the deletion [message] describes.
Future<bool> confirmDelete(BuildContext context, String message) =>
    confirmAction(context, message, context.l10n.delete);
