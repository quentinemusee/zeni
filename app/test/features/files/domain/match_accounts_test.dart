import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/files/domain/usecases/match_accounts.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';

void main() {
  final match = MatchAccounts(today: DateTime(2026, 12, 16));

  Account account(
    String name, {
    bool isLinked = false,
    Currency currency = Currency.eur,
  }) => Account(
    id: name,
    spaceId: 'me',
    kind: AccountKind.checking,
    name: name,
    balance: Money(0, currency),
    connectionId: isLinked ? 'bank' : null,
  );

  AccountTransaction operation(String account, int day, int cents) =>
      AccountTransaction(
        id: '$account-$day-$cents',
        accountId: account,
        spaceId: 'me',
        bookedAt: DateTime(2026, 12, day),
        amount: Money.eur(cents),
        rawLabel: 'CARTE',
        normalizedLabel: 'CARTE',
      );

  FileMatch matchOf(
    String text,
    List<Account> accounts, [
    List<AccountTransaction> transactions = const [],
  ]) =>
      match(utf8.encode(text), accounts: accounts, transactions: transactions);

  List<(String, int)> namesOf(FileMatch file) => [
    for (final (:account, :known) in file.accounts) (account.name, known),
  ];

  const file =
      'Date;Libellé;Montant\n'
      '14/12/2026;CARREFOUR;-45,67\n'
      '14/12/2026;CARREFOUR;-45,67\n'
      '10/12/2026;SALAIRE;1850,00\n';

  test('the account that has the operations comes first', () {
    final found = matchOf(
      file,
      [
        account('By hand'),
        account('Savings', isLinked: true),
        account('Checking', isLinked: true),
      ],
      [
        // Another amount, or another week.
        operation('By hand', 14, -999),
        operation('Savings', 9, -4567),
        operation('Savings', 10, 185000),
        // One of the two purchases, and the salary.
        operation('Checking', 14, -4567),
        operation('Checking', 10, 185000),
      ],
    );
    expect(namesOf(found), [('Checking', 2), ('Savings', 1), ('By hand', 0)]);
    expect(found.problem, isNull);
  });

  test('a file may date an operation some days away from the bank', () {
    final found = matchOf(
      'Date;Libellé;Montant\n'
      '01/12/2026;BOULANGERIE;-3,20\n'
      '02/12/2026;BOULANGERIE;-3,20\n'
      '14/12/2026;BOULANGERIE;-3,20\n',
      [account('Checking', isLinked: true)],
      [
        operation('Checking', 6, -320),
        operation('Checking', 10, -320),
        operation('Checking', 12, -320),
      ],
    );
    // The 2nd with the 6th, then the 14th with one of the others.
    expect(namesOf(found), [('Checking', 2)]);
  });

  test('an account that no bank fills waits for a file', () {
    final accounts = [
      account('Checking', isLinked: true),
      account('By hand'),
      account('Savings', isLinked: true),
      account('Cash'),
    ];
    expect(matchOf(file, accounts).accounts.map((it) => it.account.name), [
      'By hand',
      'Cash',
      'Checking',
      'Savings',
    ]);
  });

  test('each account is compared with its own lines', () {
    final found = matchOf(
      'Date;Compte;Libellé;Montant\n'
      '14/12/2026;Courant;CARREFOUR;-45,67\n'
      '13/12/2026;Courant;BOULANGERIE;-3,20\n'
      '10/12/2026;Livret;INTERETS;12,00\n',
      [account('Livret'), account('Courant')],
      [operation('Livret', 10, 1200), operation('Livret', 14, -4567)],
    );
    expect(namesOf(found), [('Livret', 1), ('Courant', 0)]);
  });

  test('an account in another currency is left out', () {
    final dollars = Currency.fromCode('USD');
    const statement =
        'Date;Label;Amount;Currency\n'
        '14/12/2026;CARREFOUR;-45,67;EUR\n'
        '10/12/2026;SALARY;1850,00;EUR\n';
    final found = matchOf(statement, [
      account('New York', currency: dollars),
      account('Paris'),
    ]);
    expect(namesOf(found), [('Paris', 0)]);
    expect(found.problem, isNull);

    final alone = matchOf(statement, [account('NY', currency: dollars)]);
    expect(alone.accounts, isEmpty);
    expect(alone.problem, FileProblem.noOperation);
  });

  test('a useless file tells why, whoever has an account', () {
    for (final accounts in [
      <Account>[],
      [account('Checking')],
    ]) {
      final found = matchOf('%PDF-1.7', accounts);
      expect(found.accounts, isEmpty);
      expect(found.problem, FileProblem.notCsv);
    }
    // One may be made for it.
    final found = matchOf(file, []);
    expect(found.accounts, isEmpty);
    expect(found.problem, isNull);
  });
}
