import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/late_changes/presentation/waiting_mark.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';

/// Tells under the figures of [spaceId] that they lack the changes kept on
/// the phone: the server works them out, the phone guesses nothing. Shows
/// nothing when no change of that space waits.
class FiguresWithout extends ConsumerWidget {
  /// Creates the caption.
  const new({
    required this.spaceId,
    this.padding = EdgeInsets.zero,
    this.alignment = AlignmentDirectional.centerStart,
    super.key,
  });

  /// The space the figures above are about.
  final String? spaceId;

  /// The room around the caption, when it shows.
  final EdgeInsetsGeometry padding;

  /// Where it stands in the width it is given.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spaceId = this.spaceId;
    if (spaceId == null || !ref.watch(figuresLackProvider(spaceId))) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final date = ref.watch(lastSyncProvider).value;
    return Padding(
      padding: padding,
      child: Align(
        alignment: alignment,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: date == null
              ? null
              : () => showDialog<void>(
                  context: context,
                  builder: (context) => AlertDialog(
                    icon: const Icon(waitingIcon),
                    content: Text(
                      l10n.figuresWithoutBody(l10n.formatDate(date)),
                    ),
                    actions: [
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(l10n.close),
                      ),
                    ],
                  ),
                ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(waitingIcon, size: 16, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.figuresWithout,
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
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
