import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/provision_frequency.dart';

void main() {
  test('gives the due dates of each frequency, in calendar order', () {
    const anchor = DueDate(11, 3);
    expect(ProvisionFrequency.yearly.dueDates(anchor), const [anchor]);
    expect(ProvisionFrequency.halfYearly.dueDates(anchor), const [
      DueDate(5, 3),
      DueDate(11, 3),
    ]);
    expect(ProvisionFrequency.quarterly.dueDates(anchor), const [
      DueDate(2, 3),
      DueDate(5, 3),
      DueDate(8, 3),
      DueDate(11, 3),
    ]);
    expect(ProvisionFrequency.twoMonths.dueDates(anchor), hasLength(6));
    expect(ProvisionFrequency.monthly.dueDates(anchor), hasLength(12));
    expect(
      ProvisionFrequency.monthly.dueDates(const DueDate(1, 31)),
      containsAll(const [DueDate(2, 29), DueDate(4, 30), DueDate(12, 31)]),
    );
  });

  test('finds the frequency of due dates', () {
    for (final frequency in ProvisionFrequency.values) {
      final dates = frequency.dueDates(const DueDate(7, 31));
      expect(ProvisionFrequency.of(dates.reversed.toList()), frequency);
    }
    expect(ProvisionFrequency.of(const []), isNull);
    expect(ProvisionFrequency.of(const [DueDate(1, 5), DueDate(3, 5)]), isNull);
    expect(ProvisionFrequency.of(const [DueDate(1, 5), DueDate(7, 6)]), isNull);
  });
}
