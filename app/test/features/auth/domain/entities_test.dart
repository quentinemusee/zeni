import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';
import 'package:zeni/features/auth/domain/entities/credentials.dart';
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

  test('the links of the mails lead to the pages of each flavor', () {
    expect(AuthLink.confirm.path(dev: false), '/auth/confirm');
    expect(AuthLink.reset.path(dev: true), '/dev/auth/reset');
  });

  test('the code of a mail is digits, whatever the spaces around', () {
    expect(MailCode.accepts(' 123 456 '), isTrue);
    expect(MailCode.clean(' 123 456\n'), '123456');
    expect(MailCode.accepts('1234567890'), isTrue);
    for (final typed in ['', '12345', '12345678901', '12345a', '12.456']) {
      expect(MailCode.accepts(typed), isFalse, reason: typed);
    }
  });

  test('a password is long enough, and no longer than the server reads', () {
    expect(PasswordRule.accepts('a' * 9), isFalse);
    expect(PasswordRule.accepts('a' * 10), isTrue);
    expect(PasswordRule.accepts('a' * 72), isTrue);
    expect(PasswordRule.accepts('a' * 73), isFalse);
    // An accent counts for two.
    expect(PasswordRule.accepts('é' * 36), isTrue);
    expect(PasswordRule.isTooLong('é' * 37), isTrue);
  });

  test('an address has a name and a domain', () {
    for (final address in ['lea@example.org', 'l.e+a@mail.example.org']) {
      expect(isEmailAddress(address), isTrue, reason: address);
    }
    for (final other in [
      '',
      'lea',
      'lea@example',
      '@example.org',
      'l ea@example.org',
      'lea@example..org',
      '${'a' * 250}@b.org',
    ]) {
      expect(isEmailAddress(other), isFalse, reason: other);
    }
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

    test('keeps the income whatever else changes', () {
      const earner = UserProfile(
        id: 'u1',
        displayName: 'Léa',
        income: Money.eur(240000),
        showsIncome: true,
      );
      final copy = earner.copyWith(displayName: 'Léo');

      expect(copy.income, const Money.eur(240000));
      expect(copy.showsIncome, isTrue);
      expect(earner, isNot(const UserProfile(id: 'u1', displayName: 'Léa')));
      expect(profile.showsIncome, isFalse);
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
