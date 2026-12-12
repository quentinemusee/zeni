import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/transactions/domain/entities/split_draft.dart';
import 'package:zeni/features/transactions/domain/repositories/transactions_repository.dart';

/// Saves a split, once the draft adds up.
final class SplitTransaction {
  /// Creates the use case.
  const new(this._repository);

  final TransactionsRepository _repository;

  /// Splits [transactionId] as [draft] says.
  Future<Result<void, Failure>> call(String transactionId, SplitDraft draft) {
    if (!draft.isValid) {
      return Future.syncValue(const Err(InvalidSplitFailure()));
    }
    return _repository.split(transactionId, [
      for (final part in draft.parts)
        (categoryId: part.categoryId!, cents: part.amount.cents),
    ]);
  }
}
