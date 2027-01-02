import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/save_button.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Creates a category of [spaceId], under [parent] if any, with [name] to
/// start from; returns its id.
Future<String?> createCategory(
  BuildContext context, {
  required String spaceId,
  Category? parent,
  String? name,
}) => _show(
  context,
  _CategorySheet(spaceId: spaceId, parent: parent, name: name),
);

/// Changes the name, icon and color of [category], hides it or deletes it.
Future<void> editCategory(BuildContext context, Category category) => _show(
  context,
  _CategorySheet(
    spaceId: category.spaceId,
    category: category,
    name: categoryName(context.l10n, category),
  ),
);

Future<String?> _show(BuildContext context, _CategorySheet sheet) async {
  if (ReadOnly.refuses(context)) return null;
  return await showSheet<String>(context, builder: (_) => sheet);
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

  /// The main category it is put in; null for a main one.
  late String? _parentId;

  @override
  void initState() {
    super.initState();
    final model = widget.category ?? widget.parent;
    _name = TextEditingController(text: widget.name);
    _icon = model?.icon;
    _color = model?.color;
    _parentId = widget.category?.parentId ?? widget.parent?.id;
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

  /// Saves, then closes with the id of the category.
  Future<void> _saveAndClose() async {
    final name = _name.text.trim();
    final category = widget.category;
    if (category != null) {
      await _close(_save(category, name));
      return;
    }
    final id = await _controller.createCategory(
      spaceId: widget.spaceId,
      parentId: _parentId,
      name: name,
      icon: _icon,
      color: _color,
    );
    if (id != null && mounted) closePage(context, id);
  }

  Future<bool> _save(Category category, String name) async {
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
      moveTo: _parentId == category.parentId ? null : (parentId: _parentId),
    );
  }

  /// Lets the user put it in a main category, or make it one. It takes the
  /// color of its new place when it had the one of the place it leaves.
  Future<void> _pickParent(List<Category> mains) async {
    final picked = await showSheet<({String? parentId})>(
      context,
      builder: (_) => _ParentSheet(mains: mains, selectedId: _parentId),
    );
    if (picked == null || !mounted) return;
    Category? main(String? id) =>
        mains.where((category) => category.id == id).firstOrNull;
    setState(() {
      final left = main(_parentId);
      final joined = main(picked.parentId);
      if (joined != null && (_color == null || _color == left?.color)) {
        _color = joined.color;
      }
      _parentId = picked.parentId;
    });
  }

  Future<void> _pickIcon() async {
    final picked = await showSheet<String>(
      context,
      builder: (_) => _IconSheet(selected: _icon),
    );
    if (picked != null && mounted) setState(() => _icon = picked);
  }

  Future<void> _delete(Category category) async {
    final confirmed = await confirmDelete(
      context,
      context.l10n.categoryDeleteConfirm(widget.name!),
    );
    if (confirmed) await _close(_controller.deleteCategory(category.id));
  }

  Future<void> _pickColor() async {
    final picked = await showSheet<String>(
      context,
      builder: (_) => _ColorSheet(initial: _color),
    );
    if (picked != null && mounted) setState(() => _color = picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final category = widget.category;
    final copy = category == null
        ? null
        : ref.watch(categoryCopyProvider(category.id));
    final all = [
      for (final other in ref.watch(categoriesProvider).value ?? <Category>[])
        if (other.spaceId == widget.spaceId) other,
    ];
    // Where it can go: the main ones, but itself and the fixed ones.
    final mains = [
      for (final other in all)
        if (other.isTopLevel && !other.isSystem && other.id != category?.id)
          other,
    ]..sort((a, b) => a.position.compareTo(b.position));
    final parent = mains.where((main) => main.id == _parentId).firstOrNull;
    // Two levels only: what has subcategories stays a main one.
    final hasChildren =
        category != null && all.any((other) => other.parentId == category.id);
    return SingleChildScrollView(
      // The label of the name stands on its frame: without room above, the
      // top of the sheet cuts it once the keyboard leaves it no height.
      padding: EdgeInsets.only(
        top: 12,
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
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: const Icon(Icons.account_tree_outlined),
            title: Text(
              parent == null
                  ? l10n.categoryParentNone
                  : l10n.categoryIn(categoryName(l10n, parent)),
            ),
            subtitle: Text(
              hasChildren ? l10n.categoryParentLocked : l10n.categoryParentHint,
            ),
            trailing: hasChildren ? null : const Icon(Icons.chevron_right),
            enabled: !hasChildren,
            onTap: () => unawaited(_pickParent(mains)),
          ),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            leading: Icon(categoryIcons[_icon] ?? Icons.label_outline),
            title: Text(l10n.categoryIcon),
            subtitle: Text(
              _icon == null || !categoryIcons.containsKey(_icon)
                  ? l10n.categoryIconChoose
                  : l10n.categoryIconLabel(_icon!),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(_pickIcon()),
          ),
          const SizedBox(height: 8),
          _Colors(
            selected: _color,
            onSelected: (color) => setState(() => _color = color),
            onCustom: () => unawaited(_pickColor()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
            child: SaveButton(
              onPressed: busy || _name.text.trim().isEmpty
                  ? null
                  : _saveAndClose,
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
  const new({
    required this.selected,
    required this.onSelected,
    required this.onCustom,
  });

  final String? selected;
  final ValueChanged<String?> onSelected;

  /// Opens the choice of an exact color.
  final VoidCallback onCustom;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    // One of its own: none of those in sight.
    final custom = categoryColors.contains(selected)
        ? null
        : categoryColor(selected);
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
          _Choice(
            label: l10n.categoryColorCustom,
            selected: custom != null,
            onTap: onCustom,
            child: CircleAvatar(
              radius: 16,
              backgroundColor: custom ?? scheme.surfaceContainerHighest,
              child: Icon(
                Icons.colorize_outlined,
                size: 18,
                color: switch (custom) {
                  null => scheme.onSurfaceVariant,
                  final color
                      when ThemeData.estimateBrightnessForColor(color) ==
                          Brightness.dark =>
                    Colors.white,
                  _ => Colors.black,
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Any color, by its hue, how vivid and how light it is, or by its code. It
/// closes with the choice.
class _ColorSheet extends StatefulWidget {
  const new({required this.initial});

  final String? initial;

  @override
  State<_ColorSheet> createState() => _ColorSheetState();
}

class _ColorSheetState extends State<_ColorSheet> {
  late HSVColor _hsv = HSVColor.fromColor(
    categoryColor(widget.initial) ?? categoryColor(categoryColors.first)!,
  );
  late final _code = TextEditingController(text: _hex);

  String get _hex {
    final value = _hsv.toColor().toARGB32() & 0xFFFFFF;
    return '#${value.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _set(HSVColor hsv) {
    setState(() => _hsv = hsv);
    _code.text = _hex;
  }

  /// A whole code typed is the color; until then the sliders stay.
  void _typed(String text) {
    final code = text.startsWith('#') ? text : '#$text';
    final color = RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(code)
        ? categoryColor(code.toUpperCase())
        : null;
    if (color != null) setState(() => _hsv = HSVColor.fromColor(color));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    HSVColor at({double? hue, double? saturation, double? value}) =>
        HSVColor.fromAHSV(
          1,
          hue ?? _hsv.hue,
          saturation ?? _hsv.saturation,
          value ?? _hsv.value,
        );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.categoryColorTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          Row(
            children: [
              CircleAvatar(radius: 28, backgroundColor: _hsv.toColor()),
              const SizedBox(width: 16),
              Expanded(
                child: TextField(
                  controller: _code,
                  maxLength: 7,
                  autocorrect: false,
                  enableSuggestions: false,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: l10n.categoryColorCode,
                    counterText: '',
                  ),
                  onChanged: _typed,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _Band(
            label: l10n.categoryColorHue,
            value: _hsv.hue,
            max: 360,
            colors: [
              for (var hue = 0; hue <= 360; hue += 60)
                at(hue: hue.toDouble(), saturation: 1, value: 1).toColor(),
            ],
            onChanged: (hue) => _set(at(hue: hue)),
          ),
          _Band(
            label: l10n.categoryColorSaturation,
            value: _hsv.saturation,
            colors: [at(saturation: 0).toColor(), at(saturation: 1).toColor()],
            onChanged: (saturation) => _set(at(saturation: saturation)),
          ),
          _Band(
            label: l10n.categoryColorBrightness,
            value: _hsv.value,
            colors: [at(value: 0).toColor(), at(value: 1).toColor()],
            onChanged: (value) => _set(at(value: value)),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => closePage(context, _hex),
            child: Text(l10n.categoryColorChoose),
          ),
        ],
      ),
    );
  }
}

/// A slider on the colors it goes through.
class _Band extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    required this.colors,
    required this.onChanged,
    this.max = 1,
  });

  final String label;
  final double value;
  final double max;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        ExcludeSemantics(child: Text(label, style: theme.textTheme.labelLarge)),
        Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 18,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    gradient: LinearGradient(colors: colors),
                  ),
                ),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbColor: theme.colorScheme.onSurface,
              ),
              child: Semantics(
                label: label,
                child: Slider(
                  value: value.clamp(0, max),
                  max: max,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Where a category goes: among the main ones, or under one of [mains]. It
/// closes with the choice.
class _ParentSheet extends StatelessWidget {
  const new({required this.mains, required this.selectedId});

  final List<Category> mains;
  final String? selectedId;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget tile({
      required String? id,
      required Widget leading,
      required String title,
    }) => ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      leading: leading,
      title: Text(title),
      trailing: id == selectedId ? const Icon(Icons.check) : null,
      selected: id == selectedId,
      onTap: () => closePage(context, (parentId: id)),
    );
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.95,
      builder: (context, scrollController) => ListView(
        controller: scrollController,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              l10n.categoryParentTitle,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          tile(
            id: null,
            leading: const CircleAvatar(child: Icon(Icons.vertical_align_top)),
            title: l10n.categoryParentNone,
          ),
          const Divider(),
          for (final main in mains)
            tile(
              id: main.id,
              leading: CategoryAvatar(category: main),
              title: categoryName(l10n, main),
            ),
        ],
      ),
    );
  }
}

/// Every icon a category can have, and a search in what they show. It closes
/// with the name of the chosen one.
class _IconSheet extends StatefulWidget {
  const new({required this.selected});

  final String? selected;

  @override
  State<_IconSheet> createState() => _IconSheetState();
}

class _IconSheetState extends State<_IconSheet> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final text = foldText(_text);
    final found = [
      for (final MapEntry(key: name, value: icon) in categoryIcons.entries)
        if (text.isEmpty ||
            foldText(l10n.categoryIconLabel(name)).contains(text))
          (name: name, icon: icon),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  hintText: l10n.categoryIconSearch,
                  prefixIcon: const Icon(Icons.search),
                ),
                textInputAction: TextInputAction.search,
                onChanged: (text) => setState(() => _text = text.trim()),
              ),
            ),
            Expanded(
              child: found.isEmpty
                  ? Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          l10n.categoryIconNone,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    )
                  : GridView.builder(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 56,
                            mainAxisExtent: 48,
                          ),
                      itemCount: found.length,
                      itemBuilder: (context, index) {
                        final (:name, :icon) = found[index];
                        return _Choice(
                          label: l10n.categoryIconLabel(name),
                          selected: name == widget.selected,
                          onTap: () => closePage(context, name),
                          child: Icon(icon),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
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
