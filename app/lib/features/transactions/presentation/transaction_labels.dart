import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/readable_label.dart';

final _titles = <(String, String?), String>{};

/// The names a transaction goes by.
extension TransactionLabels on AccountTransaction {
  /// Who was paid or paid, as short as possible: `Carrefour City` for
  /// `PAIEMENT CB 0412 CARREFOUR CITY 69003 LYON`. The full label of the bank
  /// stays on the detail.
  String get title => _titles[(rawLabel, counterparty)] ??= readableLabel(
    rawLabel,
    counterparty: counterparty,
  );
}
