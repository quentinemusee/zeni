import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/category_sheet.dart';
import 'package:zeni/features/transactions/presentation/transactions_controller.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The categories of the space: a main one opens on its subcategories, and
/// each moves by its handle.
class CategoriesPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  /// The main category whose subcategories show: one at a time, to keep the
  /// list short enough to move things in it.
  String? _openId;

  /// Where categories have been dropped: they would jump back until the
  /// server has answered.
  Map<String, int> _dropped = const {};

  /// How many moves the server has not answered yet.
  int _moving = 0;

  Future<void> _move(List<Category> siblings, int from, int to) async {
    if (ReadOnly.refuses(context)) return;
    final moved = [...siblings];
    moved.insert(to, moved.removeAt(from));
    final ids = [for (final category in moved) category.id];
    setState(() {
      _moving++;
      _dropped = {
        ..._dropped,
        for (final (index, id) in ids.indexed) id: index,
      };
    });
    final first = moved.first;
    final done = await ref
        .read(transactionsControllerProvider.notifier)
        .reorder(first.spaceId, first.parentId, ids);
    if (!mounted) return;
    setState(() {
      _moving--;
      if (!done) _dropped = const {};
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    ref.listen(categoriesProvider, (_, _) {
      if (_moving == 0 && _dropped.isNotEmpty) {
        setState(() => _dropped = const {});
      }
    });
    final spaceId = ref.watch(currentSpaceProvider).value?.id;
    final busy = ref.watch(transactionsControllerProvider).isLoading;
    final creators = spaceId == null
        ? const <String, String>{}
        : ref.watch(categoryCreatorsProvider(spaceId));
    final tree = CategoryTree(
      (ref.watch(categoriesProvider).value ?? []).where(
        (category) => category.spaceId == spaceId,
      ),
      includeHidden: true,
      positions: _dropped,
    );
    final own = [
      for (final node in tree.nodes)
        if (!node.category.isSystem) node,
    ];
    final fixed = [
      for (final node in tree.nodes)
        if (node.category.isSystem) node.category,
    ];

    return Scaffold(
      appBar: AppBar(title: Text(l10n.categoriesTitle)),
      floatingActionButton: spaceId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: busy
                  ? null
                  : () => unawaited(createCategory(context, spaceId: spaceId)),
              icon: const Icon(Icons.add),
              label: Text(l10n.categoryAdd),
            ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Text(
                l10n.categoriesHelp,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverReorderableList(
              itemCount: own.length,
              onReorderItem: (from, to) => unawaited(
                _move([for (final node in own) node.category], from, to),
              ),
              itemBuilder: (context, index) {
                final node = own[index];
                final id = node.category.id;
                return Padding(
                  key: ValueKey(id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _MainCategory(
                    node: node,
                    creators: creators,
                    index: index,
                    open: id == _openId,
                    onTap: () =>
                        setState(() => _openId = id == _openId ? null : id),
                    onMove: (from, to) =>
                        unawaited(_move(node.children, from, to)),
                  ),
                );
              },
            ),
          ),
          if (fixed.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                16,
                0,
                16,
                96,
              ).aboveNavigationBar(context),
              sliver: SliverList.list(
                children: [
                  SectionHeader(title: l10n.categoriesFixed),
                  Card(
                    child: Column(
                      children: [
                        for (final category in fixed)
                          _CategoryTile(category: category),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A main category; [open], it shows its subcategories, which move inside it,
/// and what can be done with it.
class _MainCategory extends StatelessWidget {
  const new({
    required this.node,
    required this.creators,
    required this.index,
    required this.open,
    required this.onTap,
    required this.onMove,
  });

  final CategoryNode node;

  /// The names of the other members who created some of them, by category id.
  final Map<String, String> creators;
  final int index;
  final bool open;
  final VoidCallback onTap;
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final CategoryNode(:category, :children) = node;
    return Card(
      child: AnimatedSize(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Durations.medium1,
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              expanded: open,
              child: _CategoryTile(
                category: category,
                creator: creators[category.id],
                index: index,
                // What it holds shows without opening it.
                details: open || children.isEmpty
                    ? null
                    : [
                        for (final child in children)
                          if (!child.hidden) categoryName(l10n, child),
                      ].join(', '),
                onTap: onTap,
              ),
            ),
            if (open) ...[
              ReorderableListView.builder(
                shrinkWrap: true,
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: children.length,
                onReorderItem: onMove,
                itemBuilder: (context, index) => _CategoryTile(
                  key: ValueKey(children[index].id),
                  category: children[index],
                  creator: creators[children[index].id],
                  index: index,
                  onTap: () =>
                      unawaited(editCategory(context, children[index])),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () =>
                          unawaited(editCategory(context, category)),
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(l10n.categoryEdit),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => unawaited(
                        createCategory(
                          context,
                          spaceId: category.spaceId,
                          parent: category,
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: Text(l10n.categoryAddSub),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const new({
    required this.category,
    this.creator,
    this.index,
    this.details,
    this.onTap,
    super.key,
  });

  final Category category;

  /// The other member who created it.
  final String? creator;

  /// Its place among its siblings; null when it cannot move.
  final int? index;

  /// A line under its name.
  final String? details;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final outline = Theme.of(context).colorScheme.outline;
    final hidden = category.hidden;
    final subtitle = hidden
        ? l10n.categoryHidden
        : [
            if (creator case final name?) l10n.categoryCreatedBy(name),
            if (details case final details? when details.isNotEmpty) details,
          ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.only(left: category.isTopLevel ? 16 : 40),
      leading: Opacity(
        opacity: hidden ? 0.4 : 1,
        child: CategoryAvatar(
          category: category,
          radius: category.isTopLevel ? 20 : 16,
        ),
      ),
      title: Text(
        categoryName(l10n, category),
        style: hidden ? TextStyle(color: outline) : null,
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
      trailing: switch (index) {
        null => null,
        final index => ReorderableDragStartListener(
          index: index,
          child: Tooltip(
            message: l10n.categoryReorder,
            child: SizedBox.square(
              dimension: 48,
              child: Icon(Icons.drag_handle, color: outline),
            ),
          ),
        ),
      },
    );
  }
}
