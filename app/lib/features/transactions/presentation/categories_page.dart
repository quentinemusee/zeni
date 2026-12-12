import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

enum _Action { edit, addSub, up, down, toggleHidden, delete }

/// The categories of the personal space: rename, icon, color, order, hide,
/// add and delete.
class CategoriesPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final spaceId = ref.watch(personalSpaceProvider).value?.id;
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final tree = CategoryTree(
      (ref.watch(categoriesProvider).value ?? []).where(
        (category) => category.spaceId == spaceId,
      ),
      includeHidden: true,
    );

    ref.listen(transactionsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.categoriesTitle)),
      floatingActionButton: spaceId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: busy
                  ? null
                  : () => editCategory(context, ref, spaceId: spaceId),
              icon: const Icon(Icons.add),
              label: Text(l10n.categoryAdd),
            ),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              for (final (index, node) in tree.nodes.indexed) ...[
                _CategoryTile(
                  category: node.category,
                  siblings: [for (final n in tree.nodes) n.category],
                  index: index,
                  enabled: !busy,
                ),
                for (final (childIndex, child) in node.children.indexed)
                  _CategoryTile(
                    category: child,
                    siblings: node.children,
                    index: childIndex,
                    enabled: !busy,
                  ),
              ],
            ],
          ),
          if (busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _CategoryTile extends ConsumerWidget {
  const new({
    required this.category,
    required this.siblings,
    required this.index,
    required this.enabled,
  });

  final Category category;
  final List<Category> siblings;
  final int index;
  final bool enabled;

  Future<void> _act(BuildContext context, WidgetRef ref, _Action action) async {
    final l10n = context.l10n;
    final controller = ref.read(transactionsControllerProvider.notifier);
    switch (action) {
      case _Action.edit:
        await editCategory(
          context,
          ref,
          spaceId: category.spaceId,
          category: category,
        );
      case _Action.addSub:
        await editCategory(
          context,
          ref,
          spaceId: category.spaceId,
          parentId: category.id,
        );
      case _Action.up || _Action.down:
        final ids = [for (final sibling in siblings) sibling.id];
        final target = action == _Action.up ? index - 1 : index + 1;
        ids
          ..removeAt(index)
          ..insert(target, category.id);
        await controller.reorder(category.spaceId, category.parentId, ids);
      case _Action.toggleHidden:
        await controller.setHidden(category.id, hidden: !category.hidden);
      case _Action.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            content: Text(
              l10n.categoryDeleteConfirm(categoryName(l10n, category)),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(l10n.delete),
              ),
            ],
          ),
        );
        if (confirmed ?? false) await controller.deleteCategory(category.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.only(
        left: category.isTopLevel ? 16 : 56,
        right: 8,
      ),
      leading: Opacity(
        opacity: category.hidden ? 0.4 : 1,
        child: CategoryAvatar(
          category: category,
          radius: category.isTopLevel ? 20 : 16,
        ),
      ),
      title: Text(
        categoryName(l10n, category),
        style: category.hidden
            ? TextStyle(color: theme.colorScheme.outline)
            : null,
      ),
      subtitle: category.isSystem
          ? Text(l10n.categoryFixed)
          : category.hidden
          ? Text(l10n.categoryHidden)
          : null,
      trailing: category.isSystem
          ? null
          : PopupMenuButton<_Action>(
              enabled: enabled,
              onSelected: (action) => _act(context, ref, action),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _Action.edit,
                  child: Text(l10n.categoryEdit),
                ),
                if (category.isTopLevel)
                  PopupMenuItem(
                    value: _Action.addSub,
                    child: Text(l10n.categoryAddSub),
                  ),
                if (index > 0)
                  PopupMenuItem(
                    value: _Action.up,
                    child: Text(l10n.categoryMoveUp),
                  ),
                if (index < siblings.length - 1)
                  PopupMenuItem(
                    value: _Action.down,
                    child: Text(l10n.categoryMoveDown),
                  ),
                PopupMenuItem(
                  value: _Action.toggleHidden,
                  child: Text(
                    category.hidden ? l10n.categoryShow : l10n.categoryHide,
                  ),
                ),
                if (!category.isDefault)
                  PopupMenuItem(
                    value: _Action.delete,
                    child: Text(l10n.delete),
                  ),
              ],
            ),
    );
  }
}

/// Creates a category of [spaceId] (under [parentId]), or edits [category].
Future<void> editCategory(
  BuildContext context,
  WidgetRef ref, {
  required String spaceId,
  String? parentId,
  Category? category,
}) async {
  final l10n = context.l10n;
  final result = await showDialog<({String name, String? icon, String? color})>(
    context: context,
    builder: (_) => CategoryEditDialog(
      initialName: category == null ? '' : categoryName(l10n, category),
      initialIcon: category?.icon,
      initialColor: category?.color,
    ),
  );
  if (result == null) return;
  final controller = ref.read(transactionsControllerProvider.notifier);
  if (category == null) {
    await controller.createCategory(
      spaceId: spaceId,
      parentId: parentId,
      name: result.name,
      icon: result.icon,
      color: result.color,
    );
  } else {
    // Keeping the translated default name stores no name, so the category
    // follows the app language.
    final defaultName = category.nameKey == null
        ? null
        : defaultCategoryName(l10n, category.nameKey!);
    await controller.updateCategory(
      category.id,
      name: result.name == defaultName ? null : result.name,
      icon: result.icon,
      color: result.color,
    );
  }
}

/// Name, icon and color of a category.
class CategoryEditDialog extends StatefulWidget {
  /// Creates the dialog.
  const new({
    required this.initialName,
    this.initialIcon,
    this.initialColor,
    super.key,
  });

  /// The current name.
  final String initialName;

  /// The current icon.
  final String? initialIcon;

  /// The current color.
  final String? initialColor;

  @override
  State<CategoryEditDialog> createState() => _CategoryEditDialogState();
}

class _CategoryEditDialogState extends State<CategoryEditDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  late String? _icon = widget.initialIcon;
  late String? _color = widget.initialColor;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                autofocus: widget.initialName.isEmpty,
                maxLength: 50,
                decoration: InputDecoration(labelText: l10n.categoryName),
                onChanged: (_) => setState(() {}),
              ),
              Text(l10n.categoryIcon),
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final MapEntry(key: name, value: icon)
                      in categoryIcons.entries)
                    IconButton(
                      isSelected: _icon == name,
                      style: IconButton.styleFrom(
                        backgroundColor: _icon == name
                            ? scheme.secondaryContainer
                            : null,
                      ),
                      onPressed: () => setState(() => _icon = name),
                      icon: Icon(icon),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(l10n.categoryColor),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(l10n.categoryNoColor),
                    selected: _color == null,
                    onSelected: (_) => setState(() => _color = null),
                  ),
                  for (final hex in categoryColors)
                    InkWell(
                      onTap: () => setState(() => _color = hex),
                      customBorder: const CircleBorder(),
                      child: CircleAvatar(
                        radius: 16,
                        backgroundColor: categoryColor(hex),
                        child: _color == hex
                            ? const Icon(Icons.check, color: Colors.white)
                            : null,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () => Navigator.of(context)
                    .pop((name: _name.text.trim(), icon: _icon, color: _color)),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
