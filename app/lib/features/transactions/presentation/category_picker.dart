import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// Lets the user pick a visible category of [spaceId]; returns its id.
Future<String?> pickCategory(
  BuildContext context,
  String spaceId, {
  String? selectedId,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.75,
    maxChildSize: 0.95,
    builder: (context, scrollController) => CategoryPickerList(
      spaceId: spaceId,
      selectedId: selectedId,
      scrollController: scrollController,
    ),
  ),
);

/// The visible categories of a space, as two levels.
class CategoryPickerList extends ConsumerWidget {
  /// Creates the list.
  const new({
    required this.spaceId,
    this.selectedId,
    this.scrollController,
    super.key,
  });

  /// The space whose categories are listed.
  final String spaceId;

  /// The current category, shown as selected.
  final String? selectedId;

  /// The sheet's scroll controller.
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final categories = (ref.watch(categoriesProvider).value ?? []).where(
      (category) => category.spaceId == spaceId,
    );
    final tree = CategoryTree(categories);
    return ListView(
      controller: scrollController,
      children: [
        for (final node in tree.nodes) ...[
          ListTile(
            leading: CategoryAvatar(category: node.category),
            title: Text(categoryName(l10n, node.category)),
            selected: node.category.id == selectedId,
            onTap: () => Navigator.of(context).pop(node.category.id),
          ),
          for (final child in node.children)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 56, right: 16),
              leading: CategoryAvatar(category: child, radius: 16),
              title: Text(categoryName(l10n, child)),
              selected: child.id == selectedId,
              onTap: () => Navigator.of(context).pop(child.id),
            ),
        ],
      ],
    );
  }
}
