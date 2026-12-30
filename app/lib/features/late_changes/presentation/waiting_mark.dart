import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/late_changes/domain/usecases/make_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';

/// The icon of what is not saved yet.
const IconData waitingIcon = Icons.schedule;

/// The small clock beside what a change kept on the phone is about; nothing
/// when no change waits for [target].
class WaitingMark extends ConsumerWidget {
  /// Creates the mark of the transaction or the account [target].
  const new(this.target, {this.padding = EdgeInsets.zero, super.key});

  /// The id of the transaction or the account.
  final String target;

  /// The room around the clock, when there is one.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waits = ref.watch(
      waitingTargetsProvider.select((targets) => targets.contains(target)),
    );
    if (!waits) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Icon(
        waitingIcon,
        size: 16,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        semanticLabel: context.l10n.waitingMark,
      ),
    );
  }
}

/// Tells on [messenger] that a change is kept on the phone, with the way to
/// take it back as long as it never left; nothing when the server has it.
void tellKept(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  LateChanges changes,
  Made made,
) {
  final id = made.keptId;
  if (id == null) return;
  showMessageOn(
    messenger,
    l10n.waitingKept,
    action: made.canUndo ? l10n.undo : null,
    onAction: () => unawaited(changes.undo(id)),
  );
}
