import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/accounts_overview.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';

Account account(
  String id, {
  AccountKind kind = AccountKind.checking,
  String name = 'Account',
  String? institution,
  String? connectionId,
  int cents = 0,
}) => Account(
  id: id,
  spaceId: 's1',
  kind: kind,
  name: name,
  institutionName: institution,
  connectionId: connectionId,
  balance: Money.eur(cents),
);

void main() {
  test('only current accounts count in the budget', () {
    expect(AccountKind.checking.countsInBudget, isTrue);
    expect(AccountKind.savings.countsInBudget, isFalse);
    expect(AccountKind.investment.countsInBudget, isFalse);
  });

  group('Account', () {
    test('is manual without a connection', () {
      expect(account('a').isManual, isTrue);
      expect(account('a', connectionId: 'c').isManual, isFalse);
    });

    test('has value semantics', () {
      final a = Account(
        id: 'a',
        spaceId: 's',
        connectionId: 'c',
        kind: AccountKind.savings,
        name: 'Livret A',
        institutionName: 'Boursorama',
        ibanMasked: 'FR76 •••• 0189',
        balance: const Money.eur(100),
        balanceAt: DateTime.utc(2026, 12, 12),
      );
      final same = Account(
        id: 'a',
        spaceId: 's',
        connectionId: 'c',
        kind: AccountKind.savings,
        name: 'Livret A',
        institutionName: 'Boursorama',
        ibanMasked: 'FR76 •••• 0189',
        balance: const Money.eur(100),
        balanceAt: DateTime.utc(2026, 12, 12),
      );
      expect(a, same);
      expect(a.hashCode, same.hashCode);
      expect(a, isNot(account('a')));
      expect(a.toString(), contains('Livret A'));
    });

    test('a payment card goes by its bank', () {
      String shown({required bool isCard, String? bank}) => Account(
        id: 'a',
        spaceId: 's',
        kind: AccountKind.checking,
        name: 'Visa',
        institutionName: bank,
        balance: const Money.eur(0),
        isCard: isCard,
      ).shownName;
      expect(shown(isCard: true, bank: 'BoursoBank'), 'BoursoBank');
      expect(shown(isCard: true), 'Visa');
      expect(shown(isCard: false, bank: 'BoursoBank'), 'Visa');
    });

    test('shows the end of its IBAN', () {
      String? end(String? iban) => Account(
        id: 'a',
        spaceId: 's',
        kind: AccountKind.checking,
        name: '',
        ibanMasked: iban,
        balance: const Money.eur(0),
      ).ibanEnd;
      expect(end('FR76 •••• •••• 0189'), '•••• 0189');
      expect(end('0189'), '0189');
      expect(end(null), isNull);
    });
  });

  group('BankConnection', () {
    final now = DateTime.utc(2026, 12, 12, 12);
    BankConnection connection({
      Duration left = const Duration(days: 90),
      BankConnectionStatus status = BankConnectionStatus.active,
    }) => BankConnection(
      id: 'c1',
      institutionName: 'BNP Paribas',
      institutionCountry: 'FR',
      consentExpiresAt: now.add(left),
      status: status,
      lastSyncedAt: now,
    );

    test('derives the consent state', () {
      expect(connection().consentState(now), ConsentState.valid);
      expect(
        connection(left: const Duration(days: 7)).consentState(now),
        ConsentState.expiringSoon,
      );
      expect(
        connection(left: const Duration(hours: 1)).consentState(now),
        ConsentState.expiringSoon,
      );
      expect(
        connection(left: Duration.zero).consentState(now),
        ConsentState.expired,
      );
      expect(
        connection(status: BankConnectionStatus.revoked).consentState(now),
        ConsentState.expired,
      );
    });

    test('counts the days left, rounded up', () {
      expect(connection(left: const Duration(days: 3)).daysLeft(now), 3);
      expect(connection(left: const Duration(hours: 30)).daysLeft(now), 2);
      expect(connection(left: const Duration(hours: 1)).daysLeft(now), 1);
      expect(connection(left: const Duration(days: -2)).daysLeft(now), 0);
    });

    test('has value semantics', () {
      expect(connection(), connection());
      expect(connection().hashCode, connection().hashCode);
      expect(connection(), isNot(connection(left: Duration.zero)));
      expect(connection().toString(), contains('BNP Paribas'));
    });
  });

  group('Institution', () {
    const bank = Institution(
      name: 'Crédit Agricole Île-de-France',
      country: 'FR',
    );

    test('matches ignoring case and accents', () {
      expect(bank.matches(''), isTrue);
      expect(bank.matches('credit'), isTrue);
      expect(bank.matches(' ILE-DE '), isTrue);
      expect(bank.matches('BNP'), isFalse);
    });

    test('has value semantics', () {
      const same = Institution(
        name: 'Crédit Agricole Île-de-France',
        country: 'FR',
      );
      expect(bank, same);
      expect(bank.hashCode, same.hashCode);
      expect(
        bank,
        isNot(const Institution(name: 'x', country: 'FR', logoUrl: 'l')),
      );
      expect(bank.toString(), contains('FR'));
    });
  });

  group('NetWorth', () {
    final usd = Currency('USD');
    final netWorth = NetWorth([
      const NetWorthLine(
        kind: AccountKind.checking,
        balance: Money.eur(150000),
        accountCount: 2,
      ),
      const NetWorthLine(
        kind: AccountKind.savings,
        balance: Money.eur(800000),
        accountCount: 1,
      ),
      NetWorthLine(
        kind: AccountKind.investment,
        balance: Money(5000, usd),
        accountCount: 1,
      ),
    ]);

    test('reads lines and totals each currency on its own', () {
      expect(netWorth.isEmpty, isFalse);
      expect(netWorth.line(AccountKind.savings, Currency.eur)?.accountCount, 1);
      expect(netWorth.line(AccountKind.investment, Currency.eur), isNull);
      expect(netWorth.line(AccountKind.investment, usd)?.accountCount, 1);
      expect(netWorth.total(Currency.eur), const Money.eur(950000));
      expect(netWorth.total(usd), Money(5000, usd));
      expect(const NetWorth([]).isEmpty, isTrue);
      expect(const NetWorth([]).total(Currency.eur), const Money.eur(0));
    });

    test('lists its currencies, the main one first', () {
      expect(netWorth.currencies(Currency.eur), [Currency.eur, usd]);
      expect(netWorth.currencies(usd), [usd, Currency.eur]);
      expect(netWorth.currencies(Currency('CHF')), [Currency.eur, usd]);
      expect(const NetWorth([]).currencies(Currency.eur), isEmpty);
    });

    test('totals the expected balances when a line has one', () {
      expect(netWorth.expectedTotal(Currency.eur), isNull);
      const withExpected = NetWorth([
        NetWorthLine(
          kind: AccountKind.checking,
          balance: Money.eur(150000),
          accountCount: 1,
          expectedBalance: Money.eur(140000),
        ),
        NetWorthLine(
          kind: AccountKind.savings,
          balance: Money.eur(800000),
          accountCount: 1,
        ),
      ]);
      expect(withExpected.expectedTotal(Currency.eur), const Money.eur(940000));
      expect(withExpected.expectedTotal(usd), isNull);
      expect(
        withExpected.lines.first,
        isNot(
          const NetWorthLine(
            kind: AccountKind.checking,
            balance: Money.eur(150000),
            accountCount: 1,
          ),
        ),
      );
    });

    test('lines have value semantics', () {
      const line = NetWorthLine(
        kind: AccountKind.checking,
        balance: Money.eur(1),
        accountCount: 1,
      );
      const same = NetWorthLine(
        kind: AccountKind.checking,
        balance: Money.eur(1),
        accountCount: 1,
      );
      expect(line, same);
      expect(line.hashCode, same.hashCode);
      expect(line, isNot(netWorth.lines.first));
      expect(line.toString(), contains('checking'));
    });
  });

  test('groups accounts by kind, sorted by institution then name', () {
    final groups = groupAccountsByKind([
      account('1', name: 'b', institution: 'BNP'),
      account('2', kind: AccountKind.savings, name: 'Livret A'),
      account('3', name: 'a', institution: 'bnp'),
      account('4', name: 'z', institution: 'Boursorama'),
      account('5', name: 'y'),
    ]);
    expect(groups.keys, [AccountKind.checking, AccountKind.savings]);
    expect(groups[AccountKind.checking]!.map((a) => a.id), [
      '5',
      '3',
      '1',
      '4',
    ]);
    expect(groupAccountsByKind(const []), isEmpty);
  });
}
