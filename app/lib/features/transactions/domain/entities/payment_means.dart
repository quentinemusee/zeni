import 'package:zeni/features/transactions/domain/entities/folded_text.dart';

/// How the money of an operation moved, as its bank tells it.
enum PaymentMeans {
  /// A direct debit, or the instalment of a loan: someone was allowed to
  /// take it from the account.
  directDebit,

  /// A transfer, sent or received.
  transfer,

  /// A card payment, or what the bank does not tell.
  other,
}

/// The means a bank writes at the start of [rawLabel]: `PRLV SEPA EDF`,
/// `VIR SEPA LOYER`. Banks send no code for it, only these words.
PaymentMeans paymentMeansOf(String rawLabel) {
  final first = foldText(rawLabel.trimLeft().split(_space).first);
  if (_directDebits.contains(first)) return PaymentMeans.directDebit;
  if (_transfers.contains(first)) return PaymentMeans.transfer;
  return PaymentMeans.other;
}

final _space = RegExp(r'[\s.]+');
const _directDebits = {'prlv', 'prelevement', 'prelevt', 'prlvt', 'echeance'};
const _transfers = {'vir', 'virement', 'vrt'};
