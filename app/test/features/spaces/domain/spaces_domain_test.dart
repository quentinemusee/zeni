import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/spaces/domain/usecases/watch_personal_space.dart';

import '../../../helpers/fakes.dart';

void main() {
  const personal = Space(id: 's1', kind: SpaceKind.personal);
  const shared = Space(id: 's2', kind: SpaceKind.shared, name: 'Home');

  group('Space', () {
    test('knows whether it is personal', () {
      expect(personal.isPersonal, isTrue);
      expect(shared.isPersonal, isFalse);
      expect(personal.budgetMonthStartDay, 1);
    });

    test('has value semantics', () {
      const same = Space(id: 's1', kind: SpaceKind.personal);
      expect(personal, same);
      expect(personal.hashCode, same.hashCode);
      expect(personal, isNot(shared));
      expect(shared.toString(), contains('Home'));
    });

    test('has the main currency the server gave, the euro without one', () {
      final chf = Currency('CHF');
      final swiss = Space(
        id: 's1',
        kind: SpaceKind.personal,
        givenCurrency: chf,
        mainCurrencyChosen: true,
      );
      expect(swiss.mainCurrency, chf);
      expect(swiss, isNot(personal));
      expect(
        swiss,
        isNot(Space(id: 's1', kind: SpaceKind.personal, givenCurrency: chf)),
      );
      expect(swiss.hashCode, isNot(personal.hashCode));
      // An older server tells nothing.
      expect(personal.givenCurrency, isNull);
      expect(personal.mainCurrency, Currency.eur);
      expect(personal.mainCurrencyChosen, isFalse);
    });

    test('compares default splits by member and part', () {
      const split = Space(
        id: 's2',
        kind: SpaceKind.shared,
        name: 'Home',
        expenseSplit: {'u1': 70, 'u2': 30},
      );
      const same = Space(
        id: 's2',
        kind: SpaceKind.shared,
        name: 'Home',
        expenseSplit: {'u2': 30, 'u1': 70},
      );
      expect(split, same);
      expect(split, isNot(shared));
      expect(sameSplit(null, null), isTrue);
      expect(sameSplit({'u1': 100}, null), isFalse);
      expect(sameSplit({'u1': 100}, {'u1': 100, 'u2': 0}), isFalse);
      expect(sameSplit({'u1': 60, 'u2': 40}, {'u1': 70, 'u2': 30}), isFalse);
    });
  });

  test('shows the space chosen, or the personal one', () {
    expect(shownSpace([shared, personal], 's2'), shared);
    // The user left it since.
    expect(shownSpace([personal], 's2'), personal);
    expect(shownSpace([shared, personal], null), personal);
    expect(shownSpace(const [], 's2'), isNull);
  });

  test('shows the personal space first, then the others by name', () {
    const flat = Space(id: 's3', kind: SpaceKind.shared, name: 'flat');
    const unnamed = Space(id: 's4', kind: SpaceKind.shared);
    expect(sortedSpaces([shared, unnamed, personal, flat]), [
      personal,
      unnamed,
      flat,
      shared,
    ]);
    expect(sortedSpaces([unnamed, shared]), [unnamed, shared]);
  });

  group('WatchPersonalSpace', () {
    test('emits the personal space, or null', () {
      final spaces = MockSpacesRepository();
      when(spaces.watchSpaces).thenAnswer(
        (_) => Stream.fromIterable([
          <Space>[],
          [shared, personal],
        ]),
      );
      expect(
        WatchPersonalSpace(spaces)(),
        emitsInOrder([isNull, personal, emitsDone]),
      );
    });
  });
}
