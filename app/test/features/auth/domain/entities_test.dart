import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/user_profile.dart';

void main() {
  group('AppLanguage', () {
    test('maps codes both ways', () {
      expect(AppLanguage.system.code, isNull);
      expect(AppLanguage.fromCode('fr'), AppLanguage.french);
      expect(AppLanguage.fromCode('en'), AppLanguage.english);
      expect(AppLanguage.fromCode(null), AppLanguage.system);
      expect(AppLanguage.fromCode('de'), AppLanguage.system);
    });
  });

  group('UserProfile', () {
    const profile = UserProfile(id: 'u1', displayName: '  Léa  Martin ');

    test('defaults to the device language', () {
      expect(profile.language, AppLanguage.system);
      expect(profile.avatarUrl, isNull);
    });

    test('extracts the first name', () {
      expect(profile.firstName, 'Léa');
      expect(
        const UserProfile(id: 'u1', displayName: '   ').firstName,
        isEmpty,
      );
    });

    test('copies with replaced fields', () {
      final copy = profile.copyWith(
        displayName: 'Léa',
        language: AppLanguage.french,
      );
      expect(copy.id, 'u1');
      expect(copy.displayName, 'Léa');
      expect(copy.language, AppLanguage.french);
      expect(profile.copyWith(), profile);
    });

    test('has value semantics', () {
      const same = UserProfile(id: 'u1', displayName: '  Léa  Martin ');
      expect(profile, same);
      expect(profile.hashCode, same.hashCode);
      expect(profile, isNot(profile.copyWith(displayName: 'Bob')));
      expect(profile.toString(), contains('u1'));
    });
  });
}
