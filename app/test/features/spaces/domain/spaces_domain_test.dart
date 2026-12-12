import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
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
