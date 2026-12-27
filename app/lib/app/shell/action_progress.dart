import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/action_failures.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';

/// Tells that the server works on what the user asked for, with a line at the
/// top of every page, sheet and dialog. Without it, one taps again or leaves.
class ActionProgress extends ConsumerWidget {
  /// Creates the line above [child].
  const new({required this.child, super.key});

  /// The pages.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The actions end with the session.
    final running =
        ref.watch(authUserIdProvider) != null && isActionRunning(ref);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (running)
          Positioned(
            top: MediaQuery.paddingOf(context).top,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 500),
                // Most answers come before one wonders.
                curve: const Interval(0.6, 1),
                builder: (_, shown, line) =>
                    Opacity(opacity: shown, child: line),
                child: Semantics(
                  liveRegion: true,
                  label: context.l10n.working,
                  child: const LinearProgressIndicator(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
