import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Creates a category of [spaceId], under [parent] if any.
Future<void> createCategory(
  BuildContext context, {
  required String spaceId,
  Category? parent,
}) => _show(context, _CategorySheet(spaceId: spaceId, parent: parent));

/// Changes the name, icon and color of [category], hides it or deletes it.
Future<void> editCategory(BuildContext context, Category category) => _show(
  context,
  _CategorySheet(
    spaceId: category.spaceId,
    category: category,
    name: categoryName(context.l10n, category),
  ),
);

Future<void> _show(BuildContext context, _CategorySheet sheet) async {
  if (ReadOnly.refuses(context)) return;
  await showSheet<void>(context, builder: (_) => sheet);
}

class _CategorySheet extends ConsumerStatefulWidget {
  const new({required this.spaceId, this.category, this.parent, this.name});

  final String spaceId;

  /// The category to change; null to create one.
  final Category? category;

  /// The main category of the one to create.
  final Category? parent;

  /// The current name.
  final String? name;

  @override
  ConsumerState<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends ConsumerState<_CategorySheet> {
  late final TextEditingController _name;
  late String? _icon;
  late String? _color;

  @override
  void initState() {
    super.initState();
    final model = widget.category ?? widget.parent;
    _name = TextEditingController(text: widget.name);
    _icon = model?.icon;
    _color = model?.color;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  TransactionsController get _controller =>
      ref.read(transactionsControllerProvider.notifier);

  /// Runs [action], then closes; a failure keeps the sheet and shows in it.
  Future<void> _close(Future<bool> action) async {
    if (await action && mounted) closePage(context);
  }

  Future<bool> _save() async {
    final name = _name.text.trim();
    final category = widget.category;
    if (category == null) {
      final id = await _controller.createCategory(
        spaceId: widget.spaceId,
        parentId: widget.parent?.id,
        name: name,
        icon: _icon,
        color: _color,
      );
      return id != null;
    }
    // Keeping the translated default name stores no name, so the category
    // follows the app language.
    final defaultName = switch (category.nameKey) {
      null => null,
      final key => defaultCategoryName(context.l10n, key),
    };
    return await _controller.updateCategory(
      category.id,
      name: name == defaultName ? null : name,
      icon: _icon,
      color: _color,
    );
  }

  Future<void> _delete(Category category) async {
    final confirmed = await confirmDelete(
      context,
      context.l10n.categoryDeleteConfirm(widget.name!),
    );
    if (confirmed) await _close(_controller.deleteCategory(category.id));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final category = widget.category;
    final parent = widget.parent;
    final copy = category == null
        ? null
        : ref.watch(categoryCopyProvider(category.id));
    return SingleChildScrollView(
      padding: EdgeInsets.only(
        bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Row(
              children: [
                CategoryAvatar(
                  category: Category(
                    id: '',
                    spaceId: widget.spaceId,
                    icon: _icon,
                    color: _color,
                  ),
                  radius: 28,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: category == null,
                    maxLength: categoryNameMaxLength,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: l10n.categoryName,
                      helperText: parent == null
                          ? null
                          : l10n.categoryIn(categoryName(l10n, parent)),
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ),
          _Colors(
            selected: _color,
            onSelected: (color) => setState(() => _color = color),
          ),
          const SizedBox(height: 8),
          _Icons(
            selected: _icon,
            onSelected: (icon) => setState(() => _icon = icon),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
            child: FilledButton(
              onPressed: busy || _name.text.trim().isEmpty
                  ? null
                  : () => unawaited(_close(_save())),
              child: Text(l10n.save),
            ),
          ),
          if (category != null && copy != null)
            // What the tile becomes is the answer to the tap.
            Semantics(
              liveRegion: true,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                leading: copy.isEmpty
                    ? Icon(
                        Icons.check,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : const Icon(Icons.library_add_outlined),
                title: Text(
                  copy.isEmpty ? l10n.categoryCopied : l10n.categoryCopy,
                ),
                enabled: !busy || copy.isEmpty,
                onTap: copy.isEmpty
                    ? null
                    : () => unawaited(
                        _controller.copyCategory(
                          category.id,
                          spaceId: copy.spaceId,
                        ),
                      ),
              ),
            ),
          if (category != null)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: Icon(
                category.hidden
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              title: Text(
                category.hidden ? l10n.categoryShow : l10n.categoryHide,
              ),
              enabled: !busy,
              onTap: () => unawaited(
                _close(
                  _controller.setHidden(category.id, hidden: !category.hidden),
                ),
              ),
            ),
          // Every space has the default ones: they only hide.
          if (category != null && !category.isDefault)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.delete),
              enabled: !busy,
              onTap: () => unawaited(_delete(category)),
            ),
        ],
      ),
    );
  }
}

/// The colors a category can have, all in sight.
class _Colors extends StatelessWidget {
  const new({required this.selected, required this.onSelected});

  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          _Choice(
            label: l10n.categoryNoColor,
            selected: selected == null,
            onTap: () => onSelected(null),
            child: CircleAvatar(
              radius: 16,
              backgroundColor: scheme.surfaceContainerHighest,
              child: Icon(
                Icons.format_color_reset_outlined,
                size: 18,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final (index, color) in categoryColors.indexed)
            _Choice(
              label: l10n.categoryColorNumber(index + 1),
              selected: color == selected,
              onTap: () => onSelected(color),
              child: CircleAvatar(
                radius: 16,
                backgroundColor: categoryColor(color),
              ),
            ),
        ],
      ),
    );
  }
}

/// The icons a category can have, in three rows.
class _Icons extends StatelessWidget {
  const new({required this.selected, required this.onSelected});

  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 3 * 48,
    child: GridView.count(
      crossAxisCount: 3,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        for (final (index, MapEntry(key: name, value: icon))
            in categoryIcons.entries.indexed)
          _Choice(
            label: context.l10n.categoryIconNumber(index + 1),
            selected: name == selected,
            onTap: () => onSelected(name),
            child: Icon(icon),
          ),
      ],
    ),
  );
}

/// A round choice of 48 pixels, circled when it is the current one.
class _Choice extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    selected: selected,
    child: InkResponse(
      onTap: onTap,
      radius: 24,
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: Container(
            width: 42,
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: selected
                  ? Border.all(
                      color: Theme.of(context).colorScheme.primary,
                      width: 2,
                    )
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    ),
  );
}
