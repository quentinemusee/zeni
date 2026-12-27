import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/read_only.dart';

/// Asks for one of [options], under a [title]: `null` when the user gives up
/// or keeps the [current] one.
Future<T?> chooseOne<T extends Object>(
  BuildContext context, {
  required String title,
  required List<T> options,
  required T current,
  required String Function(T option) label,
  IconData Function(T option)? icon,
}) async {
  if (ReadOnly.refuses(context)) return null;
  final chosen = await showDialog<T>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(title),
      children: [
        for (final option in options)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: icon == null ? null : Icon(icon(option)),
            title: Text(label(option)),
            selected: option == current,
            trailing: option == current ? const Icon(Icons.check) : null,
            onTap: () => Navigator.of(dialogContext).pop(option),
          ),
      ],
    ),
  );
  return chosen == current ? null : chosen;
}
