import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_tree.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// What shows of a category to create.
typedef CategoryLook = ({String name, String? icon, String? color});

/// What a space lacks to have a category of another space, in the same place.
@immutable
final class CategoryCopy {
  /// Creates a copy.
  const new({
    required this.spaceId,
    required this.main,
    this.mainId,
    this.subcategories = const [],
    this.hiddenIds = const [],
  });

  /// What [spaceId] lacks to have [source], one of the [categories].
  ///
  /// A default category is the same one in every space; a created one is the
  /// same as what reads like it, by its [name], except a system category,
  /// which has no subcategories. A main category comes with its
  /// subcategories, and a subcategory with its main category.
  factory of(
    Category source, {
    required Iterable<Category> categories,
    required String spaceId,
    required String Function(Category category) name,
  }) {
    CategoryLook look(Category category) =>
        (name: name(category), icon: category.icon, color: category.color);
    Category? same(Category category, {String? parentId}) => categories
        .where(
          (other) =>
              other.spaceId == spaceId &&
              other.parentId == parentId &&
              !other.isSystem &&
              (category.isDefault
                  ? other.nameKey == category.nameKey
                  : foldText(name(other)) == foldText(name(category))),
        )
        .firstOrNull;

    final CategoryNode(category: main, :children) =
        CategoryTree(
          categories.where((category) => category.spaceId == source.spaceId),
          includeHidden: true,
        ).nodes.firstWhere(
          (node) => node.category.id == (source.parentId ?? source.id),
        );
    final own = same(main);
    return CategoryCopy(
      spaceId: spaceId,
      main: look(main),
      mainId: own?.id,
      subcategories: [
        for (final child
            in source.isTopLevel
                ? children.where((child) => !child.hidden)
                : [source])
          if (own == null || same(child, parentId: own.id) == null) look(child),
      ],
      hiddenIds: [
        for (final category in [
          own,
          if (own != null && !source.isTopLevel) same(source, parentId: own.id),
        ])
          if (category != null && category.hidden) category.id,
      ],
    );
  }

  /// The space to complete.
  final String spaceId;

  /// The main category.
  final CategoryLook main;

  /// Its id in the space; null when it is to create.
  final String? mainId;

  /// The subcategories to create in it.
  final List<CategoryLook> subcategories;

  /// The ids of what the space has but hides, to show again.
  final List<String> hiddenIds;

  /// Whether the space lacks nothing.
  bool get isEmpty =>
      mainId != null && subcategories.isEmpty && hiddenIds.isEmpty;
}
