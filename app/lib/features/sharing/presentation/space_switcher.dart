import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/usecases/sharing_changes.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// The label of [space]: its name, or the translated personal label.
String spaceLabel(AppLocalizations l10n, Space space) =>
    space.isPersonal ? l10n.personalSpaceName : space.name ?? '';

sealed class _Choice {
  const new();
}

final class _Show extends _Choice {
  const new(this.spaceId);
  final String spaceId;
}

final class _Create extends _Choice {
  const new();
}

final class _Join extends _Choice {
  const new();
}

/// The current space's name, which switches to another space, creates one
/// or joins one.
class SpaceSwitcher extends ConsumerWidget {
  /// Creates the switcher.
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(currentSpaceProvider).value;
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    return PopupMenuButton<_Choice>(
      tooltip: '',
      onSelected: (choice) => switch (choice) {
        _Show(:final spaceId) => _show(ref, spaceId),
        _Create() => _create(context, ref),
        _Join() => _join(context),
      },
      itemBuilder: (_) => [
        for (final space in spaces)
          CheckedPopupMenuItem(
            value: _Show(space.id),
            checked: space.id == current?.id,
            child: Text(spaceLabel(l10n, space)),
          ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: const _Create(),
          child: ListTile(
            leading: const Icon(Icons.group_add_outlined),
            title: Text(l10n.spaceCreate),
          ),
        ),
        PopupMenuItem(
          value: const _Join(),
          child: ListTile(
            leading: const Icon(Icons.link),
            title: Text(l10n.spaceJoin),
          ),
        ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              current == null
                  ? l10n.personalSpaceName
                  : spaceLabel(l10n, current),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }

  void _show(WidgetRef ref, String spaceId) {
    ref.read(selectedSpaceIdProvider.notifier).select(spaceId);
    unawaited(ref.read(sharingControllerProvider.notifier).refreshAll());
  }

  Future<void> _create(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final name = await askText(
      context,
      title: l10n.spaceCreate,
      label: l10n.spaceName,
    );
    if (name == null) return;
    final created = await ref
        .read(sharingControllerProvider.notifier)
        .create(name);
    // A new group opens on its screen: inviting and its accounts come first.
    if (created && context.mounted) const SpaceRoute().go(context);
  }

  Future<void> _join(BuildContext context) async {
    final l10n = context.l10n;
    final text = await askText(
      context,
      title: l10n.spaceJoin,
      label: l10n.joinPaste,
      action: l10n.joinOpen,
      validName: false,
    );
    if (text == null || !context.mounted) return;
    final token = invitationToken(text);
    if (token == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.joinInvalid)));
      return;
    }
    InviteRoute(t: token).go(context);
  }
}

/// Asks for a text; a space name unless [validName] is false.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String? initial,
  String? action,
  bool validName = true,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextDialog(
    title: title,
    label: label,
    initial: initial,
    action: action,
    validName: validName,
  ),
);

class _TextDialog extends StatefulWidget {
  const new({
    required this.title,
    required this.label,
    required this.validName,
    this.initial,
    this.action,
  });

  final String title;
  final String label;
  final String? initial;
  final String? action;
  final bool validName;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _valid => widget.validName
      ? SharingChanges.validName(_text.text) != null
      : _text.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: widget.validName ? spaceNameMaxLength : null,
        decoration: InputDecoration(labelText: widget.label),
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _valid
              ? () => Navigator.of(context).pop(_text.text.trim())
              : null,
          child: Text(widget.action ?? l10n.save),
        ),
      ],
    );
  }
}
