import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/action_failures.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';

/// What a sheet asks its page to do once closed: the page is still there to
/// show dialogs and sheets, the sheet is not.
typedef PageAction = Future<void> Function(BuildContext context, WidgetRef ref);

/// Shows what [builder] builds in a sheet above the whole app, the
/// navigation bar included.
///
/// An action that fails tells why in the sheet: a snack bar would be hidden
/// behind it.
Future<T?> showSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(child: builder(context)),
        const _SheetFailure(),
      ],
    ),
  ),
);

/// Why the last action started from the sheet failed.
class _SheetFailure extends ConsumerStatefulWidget {
  const new();

  @override
  ConsumerState<_SheetFailure> createState() => _SheetFailureState();
}

class _SheetFailureState extends ConsumerState<_SheetFailure> {
  Failure? _failure;

  @override
  Widget build(BuildContext context) {
    listenToActions(ref, (state) {
      final failure = switch (state) {
        AsyncError(error: final Failure failure) => failure,
        _ => null,
      };
      if (failure != _failure) setState(() => _failure = failure);
    });
    final failure = _failure;
    if (failure == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: scheme.onErrorContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.l10n.failureMessage(failure),
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
