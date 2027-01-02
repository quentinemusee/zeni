import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/shell/show_sheet.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/close_page.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';
import 'package:zeni/features/transactions/domain/usecases/find_categories.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Lets the user pick a visible category of [spaceId], or create one; returns
/// its id.
Future<String?> pickCategory(
  BuildContext context,
  String spaceId, {
  String? selectedId,
}) => showCategories<String>(
  context,
  spaceId: spaceId,
  selectedId: selectedId,
  onPick: (id) => id,
);

/// Shows the visible categories of [spaceId] in a sheet, which closes with
/// what [onPick] makes of the id of the chosen one, or with what [first]
/// closes it with.
Future<T?> showCategories<T>(
  BuildContext context, {
  required String spaceId,
  required T Function(String categoryId) onPick,
  String? selectedId,
  bool withSystem = true,
  Widget? first,
  Widget? Function(String categoryId)? trailing,
}) => showSheet<T>(
  context,
  builder: (context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (context, scrollController) => _CategoryPicker(
        spaceId: spaceId,
        selectedId: selectedId,
        withSystem: withSystem,
        first: first,
        trailing: trailing,
        scrollController: scrollController,
        onPick: (id) => closePage(context, onPick(id)),
      ),
    ),
  ),
);

/// The categories of a space as two levels, or those a search finds.
class _CategoryPicker extends ConsumerStatefulWidget {
  const new({
    required this.spaceId,
    required this.selectedId,
    required this.withSystem,
    required this.first,
    required this.trailing,
    required this.scrollController,
    required this.onPick,
  });

  final String spaceId;
  final String? selectedId;
  final bool withSystem;
  final Widget? first;
  final Widget? Function(String categoryId)? trailing;
  final ScrollController scrollController;
  final ValueChanged<String> onPick;

  @override
  ConsumerState<_CategoryPicker> createState() => _CategoryPickerState();
}

class _CategoryPickerState extends ConsumerState<_CategoryPicker> {
  String _text = '';

  /// Opens the form of a new category, which asks its name, its place, its
  /// icon and its color; what it creates is the choice.
  Future<void> _create() async {
    final id = await createCategory(
      context,
      spaceId: widget.spaceId,
      name: _text.isEmpty ? null : _text,
    );
    if (id != null && mounted) widget.onPick(id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final offline = ref.watch(offlineProvider);
    final creators = ref.watch(categoryCreatorsProvider(widget.spaceId));
    final categories = {
      for (final category
          in ref.watch(categoriesProvider).value ?? <Category>[])
        if (category.spaceId == widget.spaceId) category.id: category,
    };
    String name(Category category) => categoryName(l10n, category);

    /// The fixed ones come last: they are rarely what one looks for.
    List<Category> offered({bool includeHidden = false}) {
      final tree = CategoryTree(
        categories.values,
        includeHidden: includeHidden,
      ).flattened;
      return [
        ...tree.where((category) => !category.isSystem),
        if (widget.withSystem) ...tree.where((category) => category.isSystem),
      ];
    }

    Widget tile(Category category, {required bool indented, String? parent}) {
      final details = [
        if (parent != null) l10n.categoryIn(parent),
        if (creators[category.id] case final name?)
          l10n.categoryCreatedBy(name),
      ];
      return ListTile(
        contentPadding: indented
            ? const EdgeInsets.only(left: 56, right: 16)
            : null,
        leading: CategoryAvatar(category: category, radius: indented ? 16 : 20),
        title: Text(name(category)),
        subtitle: details.isEmpty ? null : Text(details.join(' · ')),
        trailing: category.id == widget.selectedId
            ? const Icon(Icons.check)
            : widget.trailing?.call(category.id),
        selected: category.id == widget.selectedId,
        onTap: busy ? null : () => widget.onPick(category.id),
      );
    }

    Widget create(String title) => ListTile(
      leading: const CircleAvatar(child: Icon(Icons.add)),
      title: Text(title),
      // The transaction simply stays to sort.
      subtitle: offline ? Text(l10n.offlineNewCategory) : null,
      enabled: !offline,
      onTap: busy ? null : () => unawaited(_create()),
    );

    final text = foldText(_text);
    final exists = categories.values.any(
      (category) => foldText(name(category)) == text,
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            decoration: InputDecoration(
              hintText: l10n.categorySearch,
              prefixIcon: const Icon(Icons.search),
              counterText: '',
            ),
            maxLength: categoryNameMaxLength,
            textInputAction: TextInputAction.search,
            onChanged: (text) => setState(() => _text = text.trim()),
          ),
        ),
        Expanded(
          child: ListView(
            controller: widget.scrollController,
            children: _text.isEmpty
                ? [
                    if (widget.first case final first?) ...[
                      first,
                      const Divider(),
                    ],
                    create(l10n.categoryAdd),
                    for (final category in offered())
                      tile(category, indented: !category.isTopLevel),
                  ]
                : [
                    // Hidden ones too: better than creating them twice.
                    for (final category in findCategories(
                      offered(includeHidden: true),
                      _text,
                      name: name,
                    ))
                      tile(
                        category,
                        indented: false,
                        parent: switch (categories[category.parentId]) {
                          null => null,
                          final parent => name(parent),
                        },
                      ),
                    if (!exists) create(l10n.categoryCreateNamed(_text)),
                  ],
          ),
        ),
      ],
    );
  }
}
