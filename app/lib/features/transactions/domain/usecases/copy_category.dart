import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/domain/entities/category_copy.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

/// Copies a category of one space into another one, where it lives its own
/// life.
final class CopyCategory {
  /// Creates the use case.
  const new(this._repository);

  final TransactionsRepository _repository;

  /// Adds to [spaceId] what it lacks to have the category [categoryId];
  /// [name] is how a category reads.
  Future<Result<void, Failure>> call(
    String categoryId, {
    required String spaceId,
    required String Function(Category category) name,
  }) async {
    // What a copy cut short has already created must not come twice.
    final refreshed = await _repository.refresh();
    if (!refreshed.isOk) return refreshed;
    final categories = await _repository.watchCategories().first;
    final source = categories
        .where((category) => category.id == categoryId)
        .firstOrNull;
    if (source == null) return const Err(NotFoundFailure());
    return await _repository.copyCategory(
      CategoryCopy.of(
        source,
        categories: categories,
        spaceId: spaceId,
        name: name,
      ),
    );
  }
}
