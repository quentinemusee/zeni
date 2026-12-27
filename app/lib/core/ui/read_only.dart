import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';

/// Tells the widgets below whether anything can be changed; set once, above
/// every route.
///
/// Without a connection the app shows what it knows and saves nothing. What
/// starts a change (a form, a question, a switch) asks [refuses] first: the
/// user learns it before the effort, not after.
class ReadOnly extends InheritedWidget {
  /// Creates the scope.
  const new({
    required this.active,
    required this.onRetry,
    required super.child,
    super.key,
  });

  /// Whether nothing can be changed for now.
  final bool active;

  /// Looks for the connection again.
  final VoidCallback onRetry;

  /// Whether nothing can be changed for now; explains why when so.
  static bool refuses(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<ReadOnly>();
    if (scope == null || !scope.active) return false;
    showDialog<void>(
      context: context,
      builder: (context) => _Explanation(onRetry: scope.onRetry),
    );
    return true;
  }

  @override
  bool updateShouldNotify(ReadOnly oldWidget) => oldWidget.active != active;
}

class _Explanation extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      icon: const Icon(Icons.cloud_off_outlined),
      title: Text(l10n.offlineTitle),
      content: Text(l10n.offlineReadOnly),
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
