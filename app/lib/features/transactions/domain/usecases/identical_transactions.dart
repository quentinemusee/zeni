import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

/// The other transactions of [all] that read like the one with [id], in its
/// space, and that a rule may still move: nobody chose their category, and
/// they are neither split nor a transfer.
List<AccountTransaction> identicalTransactions(
  List<AccountTransaction> all,
  String id,
) {
  final source = all.where((transaction) => transaction.id == id).firstOrNull;
  if (source == null || source.normalizedLabel.isEmpty) return const [];
  return [
    for (final transaction in all)
      if (transaction.id != source.id &&
          transaction.spaceId == source.spaceId &&
          transaction.normalizedLabel == source.normalizedLabel &&
          !transaction.manuallyCategorized &&
          !transaction.isTransfer &&
          !transaction.isSplit)
        transaction,
  ];
}
