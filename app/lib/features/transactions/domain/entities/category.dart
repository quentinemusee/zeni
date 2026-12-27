import 'package:meta/meta.dart';

/// The fixed categories every space has.
enum CategorySystemKind {
  /// Money coming in.
  income,

  /// Money put aside, which feeds the monthly savings goal.
  savings,

  /// A transfer between two accounts of the space: neither spent nor earned.
  transfer,

  /// Not sorted yet.
  uncategorized,
}

/// The longest name a category can have.
const categoryNameMaxLength = 50;

/// A category or subcategory of a space.
@immutable
final class Category {
  /// Creates a category.
  const new({
    required this.id,
    required this.spaceId,
    this.parentId,
    this.nameKey,
    this.name,
    this.icon,
    this.color,
    this.systemKind,
    this.position = 0,
    this.hidden = false,
    this.createdBy,
  });

  /// The category id.
  final String id;

  /// The space it belongs to.
  final String spaceId;

  /// The parent category, `null` for a top-level one.
  final String? parentId;

  /// The key of a default category, translated by the app until renamed.
  final String? nameKey;

  /// The name given by the user; `null` keeps the translated default.
  final String? name;

  /// A Material Symbols name.
  final String? icon;

  /// An `#RRGGBB` color.
  final String? color;

  /// Set for the four fixed categories.
  final CategorySystemKind? systemKind;

  /// Order among its siblings.
  final int position;

  /// Hidden from the pickers.
  final bool hidden;

  /// The user who created it; null for a default one.
  final String? createdBy;

  /// Whether it is one of the fixed categories, which cannot change.
  bool get isSystem => systemKind != null;

  /// Whether it comes from the default list (hidden rather than deleted).
  bool get isDefault => nameKey != null;

  /// Whether it is a top-level category.
  bool get isTopLevel => parentId == null;

  @override
  bool operator ==(Object other) =>
      other is Category &&
      other.id == id &&
      other.spaceId == spaceId &&
      other.parentId == parentId &&
      other.nameKey == nameKey &&
      other.name == name &&
      other.icon == icon &&
      other.color == color &&
      other.systemKind == systemKind &&
      other.position == position &&
      other.hidden == hidden &&
      other.createdBy == createdBy;

  @override
  int get hashCode => Object.hash(
    id,
    spaceId,
    parentId,
    nameKey,
    name,
    icon,
    color,
    systemKind,
    position,
    hidden,
    createdBy,
  );

  @override
  String toString() => 'Category($id, ${name ?? nameKey})';
}
