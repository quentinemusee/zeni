import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/transactions/domain/entities/whole_names.dart';

void main() {
  // As much of it as the bank keeps.
  const name = 'MONSIEUR MARTINO ALEXAND';
  const cut = 'VIR INST $name';

  test('a name cut short is completed by the labels that have it whole', () {
    expect(name, hasLength(24));
    expect(
      wholeLabels([
        cut,
        '$cut LOYER',
        'VIREMENT EMIS WEB $name',
        'VIR SEPA DE Monsieur Martino Alexandre REF 12',
        'CB LIDL',
      ]),
      {
        cut: '${cut}RE',
        '$cut LOYER': '${cut}RE LOYER',
        'VIREMENT EMIS WEB $name': 'VIREMENT EMIS WEB ${name}RE',
      },
    );
  });

  test('nothing is guessed', () {
    // Nobody else tells the name.
    expect(wholeLabels([cut, '$cut LOYER', 'CB LIDL']), isEmpty);
    // Two people go by it.
    expect(
      wholeLabels([cut, 'VIR SEPA ${name}RE', 'VIR SEPA ${name}RA']),
      isEmpty,
    );
    // It is written elsewhere as it is: it was whole.
    expect(wholeLabels([cut, 'VIR SEPA $name']), isEmpty);
    // A shorter name fits, and is left alone.
    expect(
      wholeLabels(['VIR INST MARTIN ALEX', 'VIR SEPA MARTIN ALEXANDRE']),
      isEmpty,
    );
  });
}
