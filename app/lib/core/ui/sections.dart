import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/ui/loading_placeholders.dart';

/// The title of a part of a page, with an optional way to see more.
class SectionHeader extends StatelessWidget {
  /// Creates a header.
  const new({
    required this.title,
    this.action,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(4, 28, 4, 8),
    super.key,
  });

  /// The title.
  final String title;

  /// The label of the button that shows more.
  final String? action;

  /// Shows more.
  final VoidCallback? onAction;

  /// The space around the header.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // It tells where the user is, whatever the figures below become.
    return KeepWhileLoading(
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title, style: theme.textTheme.titleMedium),
              ),
            ),
            if (action != null)
              TextButton(onPressed: onAction, child: Text(action!)),
          ],
        ),
      ),
    );
  }
}

/// What a page shows while it has nothing to show: why, and what to do.
class EmptyState extends StatelessWidget {
  /// Creates the state.
  const new({
    required this.icon,
    required this.title,
    this.text,
    this.action,
    this.onAction,
    super.key,
  });

  /// An icon that sums the page up.
  final IconData icon;

  /// What there is to know.
  final String title;

  /// More details.
  final String? text;

  /// The label of the button that helps.
  final String? action;

  /// What the button does.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: scheme.primaryContainer,
            foregroundColor: scheme.onPrimaryContainer,
            child: Icon(icon, size: 30),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: theme.textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          if (text != null) ...[
            const SizedBox(height: 6),
            Text(
              text!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: 20),
            FilledButton.tonal(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}
