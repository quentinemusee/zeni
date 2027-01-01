import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/transactions/domain/entities/payment_means.dart';

void main() {
  test('a bank writes the means at the start of its label', () {
    expect(paymentMeansOf('PRLV SEPA EDF CLIENTS'), PaymentMeans.directDebit);
    expect(paymentMeansOf('Prélèvement Free Mobile'), PaymentMeans.directDebit);
    expect(paymentMeansOf(' ECHEANCE PRET 0042'), PaymentMeans.directDebit);
    expect(paymentMeansOf('VIR SEPA LOYER'), PaymentMeans.transfer);
    expect(paymentMeansOf('VIREMENT PERMANENT EPARGNE'), PaymentMeans.transfer);
    expect(paymentMeansOf('VIR.INST RECU'), PaymentMeans.transfer);
  });

  test('anything else tells nothing', () {
    expect(paymentMeansOf('CARTE 12/11 NETFLIX.COM'), PaymentMeans.other);
    expect(paymentMeansOf('NETFLIX PRLV'), PaymentMeans.other);
    expect(paymentMeansOf(''), PaymentMeans.other);
  });
}
