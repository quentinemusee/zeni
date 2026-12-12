import 'package:meta/meta.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';

/// A top-level category with its subcategories, in order.
@immutable
final class CategoryNode {
  /// Creates a node.
  const new(this.category, this.children);

  /// The top-level category.
  final Category category;

  /// Its subcategories.
  final List<Category> children;
}

/// The categories of a space as two ordered levels.
@immutable
final class CategoryTree {
  /// Builds the tree of [categories]; hidden ones are left out unless
  /// [includeHidden]. Subcategories whose parent is missing are dropped.
  new(Iterable<Category> categories, {bool includeHidden = false})
    : nodes = _build(categories, includeHidden: includeHidden);

  static List<CategoryNode> _build(
    Iterable<Category> categories, {
    required bool includeHidden,
  }) {
    final visible = [
      for (final category in categories)
        if (includeHidden || !category.hidden) category,
    ]..sort(_compare);
    return [
      for (final top in visible)
        if (top.isTopLevel)
          CategoryNode(top, [
            for (final child in visible)
              if (child.parentId == top.id) child,
          ]),
    ];
  }

  /// The top-level categories, with their subcategories.
  final List<CategoryNode> nodes;

  /// Every category of the tree, parents before their children.
  Iterable<Category> get flattened sync* {
    for (final node in nodes) {
      yield node.category;
      yield* node.children;
    }
  }

  static int _compare(Category a, Category b) {
    final byPosition = a.position.compareTo(b.position);
    return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
  }
}
