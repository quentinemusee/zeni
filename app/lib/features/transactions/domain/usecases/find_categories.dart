import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// The [categories] whose [name] contains [text], whatever its accents and
/// its case; those that start with it come first.
List<Category> findCategories(
  Iterable<Category> categories,
  String text, {
  required String Function(Category category) name,
}) {
  final needle = foldText(text);
  final first = <Category>[];
  final then = <Category>[];
  for (final category in categories) {
    final folded = foldText(name(category));
    if (folded.startsWith(needle)) {
      first.add(category);
    } else if (folded.contains(needle)) {
      then.add(category);
    }
  }
  return [...first, ...then];
}
