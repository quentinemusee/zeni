import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/sync/waiting_for_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/sections.dart';

/// Holds what a form edits as it was when its page opened. A refresh would
/// otherwise take the form away before it closes: what it has just deleted
/// leaves the cache first.
class EditedItem<T extends Object> extends StatefulWidget {
  /// Creates the holder of [item].
  const new({
    required this.loaded,
    required this.item,
    required this.builder,
    super.key,
  });

  /// Whether the cache holds what [item] is part of.
  final bool loaded;

  /// What to edit, `null` until it is loaded or when it no longer exists.
  final T? item;

  /// Builds the form.
  final Widget Function(BuildContext context, T item) builder;

  @override
  State<EditedItem<T>> createState() => _EditedItemState<T>();
}

class _EditedItemState<T extends Object> extends State<EditedItem<T>> {
  T? _item;

  @override
  Widget build(BuildContext context) {
    final item = _item ??= widget.item;
    if (item != null) return widget.builder(context, item);
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: widget.loaded
            ? EmptyState(
                icon: Icons.search_off,
                title: context.l10n.failureMessage(const NotFoundFailure()),
              )
            : const WaitingForSync(),
      ),
    );
  }
}
