import 'package:meta/meta.dart';

/// How a rule compares its pattern with a normalized label.
enum RuleMatchKind {
  /// The label equals the pattern (learnt from a correction).
  exact,

  /// The label contains the pattern.
  contains,
}

/// A rule that gives new transactions of a space their category.
@immutable
final class CategorizationRule {
  /// Creates a rule.
  const new({
    required this.id,
    required this.spaceId,
    required this.matchKind,
    required this.pattern,
    required this.categoryId,
    this.hits = 0,
  });

  /// The rule id.
  final String id;

  /// The space it applies to.
  final String spaceId;

  /// Exact label or fragment.
  final RuleMatchKind matchKind;

  /// The normalized label or fragment.
  final String pattern;

  /// The category it gives.
  final String categoryId;

  /// How many corrections confirmed it.
  final int hits;

  @override
  bool operator ==(Object other) =>
      other is CategorizationRule &&
      other.id == id &&
      other.spaceId == spaceId &&
      other.matchKind == matchKind &&
      other.pattern == pattern &&
      other.categoryId == categoryId &&
      other.hits == hits;

  @override
  int get hashCode =>
      Object.hash(id, spaceId, matchKind, pattern, categoryId, hits);
}
