import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';

/// Tells the widgets below whether anything can be changed; set once, above
/// every route.
///
/// Without a connection the app shows what it knows and saves nothing, but
/// the few kinds of change the phone keeps for later ([kept]). What starts a
/// change (a form, a question, a switch) asks [refuses] first: the user
/// learns it before the effort, not after.
class ReadOnly extends InheritedWidget {
  /// Creates the scope.
  const new({
    required this.active,
    required this.onRetry,
    required super.child,
    this.kept = const {},
    super.key,
  });

  /// Whether nothing can be changed for now.
  final bool active;

  /// Looks for the connection again.
  final VoidCallback onRetry;

  /// The kinds of change that are kept on the phone and sent later, as the
  /// server names them: none when it does not take any late.
  final Set<String> kept;

  /// Whether a change cannot be made for now; explains why when so. A change
  /// of the kind [keeps] goes on when the phone keeps that kind.
  static bool refuses(BuildContext context, {String? keeps}) {
    final scope = context.getInheritedWidgetOfExactType<ReadOnly>();
    if (scope == null || !scope.active) return false;
    if (keeps != null && scope.kept.contains(keeps)) return false;
    showDialog<void>(
      context: context,
      builder: (context) => _Explanation(
        onRetry: scope.onRetry,
        keepsSome: scope.kept.isNotEmpty,
      ),
    );
    return true;
  }

  /// Whether a change of the kind [keeps] would be kept on the phone rather
  /// than made: what it cannot keep with it is then left out of the forms.
  static bool keeping(BuildContext context, String keeps) {
    final scope = context.getInheritedWidgetOfExactType<ReadOnly>();
    return scope != null && scope.active && scope.kept.contains(keeps);
  }

  @override
  bool updateShouldNotify(ReadOnly oldWidget) =>
      oldWidget.active != active || !setEquals(oldWidget.kept, kept);
}

class _Explanation extends StatelessWidget {
  const new({required this.onRetry, required this.keepsSome});

  final VoidCallback onRetry;
  final bool keepsSome;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      icon: const Icon(Icons.cloud_off_outlined),
      title: Text(l10n.offlineTitle),
      content: Text(
        keepsSome ? l10n.offlineNeedsConnection : l10n.offlineReadOnly,
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            onRetry();
          },
          child: Text(l10n.retry),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.close),
        ),
      ],
    );
  }
}
