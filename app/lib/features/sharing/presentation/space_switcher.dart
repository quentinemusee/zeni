import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/usecases/sharing_changes.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// The label of [space]: its name, or the translated personal label.
String spaceLabel(AppLocalizations l10n, Space space) =>
    space.isPersonal ? l10n.personalSpaceName : space.name ?? '';

/// Asks how to add a group: a new one, or the one of an invitation.
Future<void> addSpace(BuildContext context, WidgetRef ref) async {
  if (ReadOnly.refuses(context)) return;
  final add = await showSheet<Future<void> Function()>(
    context,
    builder: (sheetContext) {
      final l10n = sheetContext.l10n;
      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          ListTile(
            leading: const Icon(Icons.group_add_outlined),
            title: Text(l10n.spaceCreate),
            onTap: () =>
                Navigator.of(sheetContext)
                    .pop(() => _createSpace(context, ref)),
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: Text(l10n.spaceJoin),
            onTap: () =>
                Navigator.of(sheetContext).pop(() => _joinSpace(context)),
          ),
        ],
      );
    },
  );
  if (add != null && context.mounted) await add();
}

Future<void> _createSpace(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final controller = ref.read(sharingControllerProvider.notifier);
  // What the user started from may leave with the space it belongs to.
  final router = GoRouter.of(context);
  final name = await askText(
    context,
    title: l10n.spaceCreate,
    label: l10n.spaceName,
    maxLength: spaceNameMaxLength,
  );
  if (name == null) return;
  // A new group opens on its screen: inviting and its accounts come first.
  if (await controller.create(name)) {
    unawaited(router.push<void>(const SpaceRoute().location));
  }
}

Future<void> _joinSpace(BuildContext context) async {
  final l10n = context.l10n;
  final text = await askText(
    context,
    title: l10n.spaceJoin,
    label: l10n.joinPaste,
    action: l10n.joinOpen,
  );
  if (text == null || !context.mounted) return;
  final token = invitationToken(text);
  if (token == null) {
    showMessage(context, l10n.joinInvalid);
    return;
  }
  unawaited(InviteRoute(t: token).push<void>(context));
}
