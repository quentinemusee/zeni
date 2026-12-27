import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/files/domain/entities/statement.dart';
import 'package:zeni/features/files/domain/entities/statement_table.dart';
import 'package:zeni/features/files/domain/usecases/read_statement.dart';

void main() {
  final reader = ReadStatement(
    currency: Currency.eur,
    today: DateTime(2026, 12, 16),
    accountName: 'Compte joint',
  );

  Statement read(String text) =>
      (reader(utf8.encode(text)) as StatementRead).statement;

  FileProblem problemOf(List<int> bytes) =>
      (reader(Uint8List.fromList(bytes)) as StatementUnreadable).problem;

  List<(String, int)> linesOf(Statement statement) => [
    for (final line in statement.lines) (line.label, line.amount.cents),
  ];

  group('a file without names', () {
    test('may have the money in two columns', () {
      final statement = read(
        '14/12/2026;CARREFOUR;45,67;\n'
        '10/12/2026;SALAIRE;;1850,00\n'
        '03/12/2026;BOULANGERIE;12,50;\n',
      );
      expect(linesOf(statement), [
        ('CARREFOUR', -4567),
        ('SALAIRE', 185000),
        ('BOULANGERIE', -1250),
      ]);
      expect(statement.balance, isNull);
      expect(statement.layout.hasTwoAmounts, isTrue);
    });

    test('may have what comes in before what goes out', () {
      expect(
        linesOf(
          read(
            '14/12/2026;CARREFOUR;0,00;-45,67\n'
            '10/12/2026;SALAIRE;1850,00;0,00\n',
          ),
        ),
        [('CARREFOUR', -4567), ('SALAIRE', 185000)],
      );
    });

    test('may have a running balance, on either side of the amount', () {
      final newestFirst = read(
        '14/12/2026;CARREFOUR;-45,67;2345,67\n'
        '10/12/2026;SALAIRE;1850,00;2391,34\n'
        '03/12/2026;BOULANGERIE;-12,50;541,34\n',
      );
      expect(linesOf(newestFirst), [
        ('CARREFOUR', -4567),
        ('SALAIRE', 185000),
        ('BOULANGERIE', -1250),
      ]);
      expect(newestFirst.balance, (
        amount: const Money.eur(234567),
        date: DateTime(2026, 12, 14),
      ));

      final oldestFirst = read(
        '03/12/2026;BOULANGERIE;541,34;-12,50\n'
        '10/12/2026;SALAIRE;2391,34;1850,00\n'
        '14/12/2026;CARREFOUR;2345,67;-45,67\n',
      );
      expect(linesOf(oldestFirst), [
        ('BOULANGERIE', -1250),
        ('SALAIRE', 185000),
        ('CARREFOUR', -4567),
      ]);
      expect(oldestFirst.balance?.amount, const Money.eur(234567));
    });

    test('has the first of its amounts when nothing tells them apart', () {
      expect(
        linesOf(
          read(
            '14/12/2026;CARREFOUR;-45,67;12,00\n'
            '10/12/2026;SALAIRE;1850,00;13,00\n',
          ),
        ),
        [('CARREFOUR', -4567), ('SALAIRE', 185000)],
      );
    });

    test('may name its columns with words of its own', () {
      final statement = read(
        'Quand;Quoi;Combien;Rubrique\n'
        '14/12/2026;CARREFOUR LYON;-45;Courses\n'
        '10/12/2026;SALAIRE NOVA;1850;\n',
      );
      expect(linesOf(statement), [
        ('CARREFOUR LYON', -4500),
        ('SALAIRE NOVA', 185000),
      ]);
      expect(statement.table.start, 1);
      expect(
        [for (final column in statement.table.columns) column.name],
        ['Quand', 'Quoi', 'Combien', 'Rubrique'],
      );
      expect(
        statement.table.of(ColumnKind.text).map((column) => column.index),
        [1, 3],
      );
      expect(statement.table.of(ColumnKind.amount).single.example, '-45');
    });
  });

  group('the way the money goes', () {
    test('may stand in a column of its own', () {
      expect(
        linesOf(
          read(
            'Date;Libellé;Montant;Sens\n'
            '14/12/2026;CARREFOUR;45,67;D\n'
            '10/12/2026;SALAIRE;1850,00;C\n',
          ),
        ),
        [('CARREFOUR', -4567), ('SALAIRE', 185000)],
      );
      expect(
        linesOf(
          read(
            'Date,Description,Amount,Type\n'
            '2026-12-14,Carrefour,45.67,Debit\n'
            '2026-12-10,Salary,1850.00,Credit\n',
          ),
        ),
        [('Carrefour', -4567), ('Salary', 185000)],
      );
    });

    test('is the one of the signs when there are some', () {
      expect(
        linesOf(
          read(
            'Date;Libellé;Montant;Sens\n'
            '14/12/2026;CARREFOUR;-45,67;D\n'
            '10/12/2026;SALAIRE;1850,00;C\n'
            '09/12/2026;ANNULATION;-3,00;C\n',
          ),
        ).last,
        ('ANNULATION', -300),
      );
    });

    test('may have to be turned round', () {
      final statement = read(
        'Date;Libellé;Montant\n'
        '14/12/2026;CARREFOUR;45,67\n'
        '10/12/2026;BOULANGERIE;12,50\n',
      );
      expect(statement.onlyBringsMoney, isTrue);
      final turned = reader.read(
        statement.table,
        statement.layout.copyWith(isReversed: true),
      );
      expect(linesOf(turned), [('CARREFOUR', -4567), ('BOULANGERIE', -1250)]);
      expect(turned.onlyBringsMoney, isFalse);
    });
  });

  group('a row that brings nothing', () {
    test('is told with its reason', () {
      final statement = read(
        'Date,Payee,Amount,Currency,Status\n'
        '2026-12-14,Carrefour,-45.67,EUR,Booked\n'
        '2026-12-13,Hotel,-80.00,EUR,Pending\n'
        '2026-12-12,London,-30.00,GBP,Booked\n'
        '2026-12-11,Card check,0.00,EUR,Booked\n'
        '2026-12-10,,-5.00,EUR,Booked\n'
        ',Total,-160.67,EUR,\n',
      );
      expect(linesOf(statement), [('Carrefour', -4567)]);
      expect(
        [for (final (:reason, text: _) in statement.skipped) reason],
        [
          SkipReason.notBooked,
          SkipReason.otherCurrency,
          SkipReason.noAmount,
          SkipReason.noLabel,
          SkipReason.noDay,
        ],
      );
      expect(
        statement.skipped.first.text,
        '2026-12-13 · Hotel · -80.00 · EUR · Pending',
      );
    });

    test('leaves the others when its amount cannot be read', () {
      expect(
        linesOf(
          read(
            'Date;Libellé;Montant\n'
            '14/12/2026;CARREFOUR;-45,67\n'
            '13/12/2026;ILLISIBLE;voir agence\n'
            '10/12/2026;SALAIRE;1850,00\n',
          ),
        ),
        [('CARREFOUR', -4567), ('SALAIRE', 185000)],
      );
    });
  });

  group('the days', () {
    test('are American when they cannot be anything else', () {
      expect(
        read(
          'Date,Description,Amount\n'
          '12/01/2026,Bakery,-12.50\n'
          '12/14/2026,Carrefour,-45.67\n',
        ).lastDay,
        DateTime(2026, 12, 14),
      );
      // Later than what a bank announces.
      expect(
        read(
          'Date,Description,Amount\n'
          '12/02/2026,Bakery,-12.50\n'
          '01/12/2026,Carrefour,-45.67\n',
        ).lastDay,
        DateTime(2026, 12),
      );
    });

    test('may be told apart by hand', () {
      final statement = read(
        'Date,Description,Amount\n'
        '05/06/2026,Bakery,-12.50\n',
      );
      expect(statement.firstDay, DateTime(2026, 6, 5));
      expect(
        reader
            .read(
              statement.table,
              statement.layout.copyWith(isMonthFirst: true),
            )
            .firstDay,
        DateTime(2026, 5, 6),
      );
    });

    test('make sense both ways, or only one', () {
      bool isDoubtful(List<String> days) => ReadStatement.hasDoubtfulDays(
        read(
          [
            'Date;Label;Amount',
            for (final day in days) '$day;A;-1,50',
          ].join('\n'),
        ),
      );
      expect(isDoubtful(['05/06/2026', '07/07/2026']), isTrue);
      expect(isDoubtful(['05/06/2026', '13/07/2026']), isFalse);
      expect(isDoubtful(['06/06/2026', '07/07/2026']), isFalse);
      expect(isDoubtful(['2026-06-05']), isFalse);
    });

    test('are those of the booking when the file has several', () {
      expect(
        read(
          'Date valeur;Date opération;Date comptabilisation;Texte;Montant\n'
          '11/12/2026;12/12/2026;14/12/2026;CARREFOUR;-45,67\n',
        ).lastDay,
        DateTime(2026, 12, 14),
      );
      expect(
        read(
          'Date de valeur;Date opération;Libellé;Montant\n'
          '11/12/2026;12/12/2026;CARREFOUR;-45,67\n',
        ).lastDay,
        DateTime(2026, 12, 12),
      );
    });
  });

  group('a file of several accounts', () {
    const text =
        'Date;Compte;Numéro de compte;Libellé;Montant;Solde\n'
        '14/12/2026;Compte courant;0001;CARREFOUR;-45,67;500,00\n'
        '13/12/2026;Compte courant;0001;BOULANGERIE;-3,20;545,67\n'
        '12/12/2026;Compte joint;0002;EDF;-85,00;900,00\n'
        ';;;TOTAL;;\n';

    test('gives the one that has the name of the account', () {
      final statement = read(text);
      expect(statement.accounts, ['Compte joint', 'Compte courant']);
      expect(statement.account, 'Compte joint');
      expect(linesOf(statement), [('EDF', -8500)]);
      expect(statement.balance?.amount, const Money.eur(90000));
    });

    test('gives another when asked', () {
      final statement = read(text);
      final other = reader.read(
        statement.table,
        statement.layout,
        account: 'Compte courant',
      );
      expect(linesOf(other), [('CARREFOUR', -4567), ('BOULANGERIE', -320)]);
      expect(other.balance?.amount, const Money.eur(50000));
    });

    test('gives the one with the most operations when no name tells', () {
      expect(
        read(text.replaceAll('Compte joint', 'Livret')).account,
        'Compte courant',
      );
    });

    test('is not one that gives the account of each payee', () {
      final statement = read(
        'Date;Libellé;Montant;IBAN\n'
        '14/12/2026;CARREFOUR;-45,67;\n'
        '13/12/2026;LOYER;-900,00;FR7612345\n'
        '12/12/2026;EDF;-85,00;FR7667890\n',
      );
      expect(statement.accounts, isEmpty);
      expect(statement.account, isNull);
      expect(statement.lines, hasLength(3));
    });
  });

  group('the balance', () {
    StatedBalance? balanceOf(String text) => read(text).balance;

    test('of a day before the last operation tells nothing', () {
      expect(
        balanceOf(
          'Solde au 10/12/2026;500,00\n'
          'Date;Libellé;Montant\n'
          '14/12/2026;CARREFOUR;-45,67\n',
        ),
        isNull,
      );
    });

    test('is the latest that the file gives', () {
      expect(
        balanceOf(
          'Solde initial au 15/12/2026;1,00\n'
          'Solde au 14/12/2026;500,00\n'
          'Solde au 15/12/2026;480,00\n'
          'Solde à venir;voir agence\n'
          'Date;Libellé;Montant\n'
          '14/12/2026;CARREFOUR;-45,67\n',
        ),
        (amount: const Money.eur(48000), date: DateTime(2026, 12, 15)),
      );
    });

    test('moves by the last operations that have none', () {
      expect(
        balanceOf(
          'Date;Libellé;Montant;Solde\n'
          '14/12/2026;CARREFOUR;-45,67;\n'
          '13/12/2026;BOULANGERIE;-3,00;100,00\n'
          '12/12/2026;EDF;-85,00;103,00\n',
        )?.amount,
        const Money.eur(5433),
      );
    });

    test('of operations of the same day follows their order', () {
      const oldest =
          '14/12/2026;EDF;-85,00;103,00\n'
          '14/12/2026;BOULANGERIE;-3,00;100,00\n';
      const newest =
          '14/12/2026;BOULANGERIE;-3,00;100,00\n'
          '14/12/2026;EDF;-85,00;103,00\n';
      for (final rows in [oldest, newest]) {
        expect(
          balanceOf('Date;Libellé;Montant;Solde\n$rows')?.amount,
          const Money.eur(10000),
        );
      }
    });

    test('is left out when it does not follow the operations', () {
      expect(
        balanceOf(
          'Date;Libellé;Montant;Solde\n'
          '14/12/2026;BOULANGERIE;-3,00;100,00\n'
          '13/12/2026;EDF;-85,00;999,00\n',
        ),
        isNull,
      );
    });

    test('is not looked for in endless numbers', () {
      const row = '14/12/2026;CARREFOUR;-45,67\n';
      for (final number in ['1' * 999, '111.' * 249]) {
        expect(balanceOf('${row}Solde${';$number' * 99}\n' * 10), isNull);
      }
    });

    test('is unknown when its column holds nothing for them', () {
      expect(
        balanceOf(
          'Date;Libellé;Montant;Solde;Devise\n'
          '14/12/2026;BOULANGERIE;-3,00;;EUR\n'
          '13/12/2026;LONDON;-85,00;999,00;GBP\n',
        ),
        isNull,
      );
    });
  });

  test('a formula is a text again', () {
    expect(
      read("Date;Libellé;Montant\n14/12/2026;'-10 % CARREFOUR;-45,67\n")
          .lines
          .single
          .label,
      '-10 % CARREFOUR',
    );
  });

  group('a file that gives nothing', () {
    test('may be something else than a table', () {
      expect(problemOf([80, 75, 3, 4, 0, 0]), FileProblem.notCsv);
      expect(problemOf(utf8.encode('%PDF-1.7 …')), FileProblem.notCsv);
      expect(
        problemOf(utf8.encode('\n<!DOCTYPE html><html></html>')),
        FileProblem.notCsv,
      );
      expect(problemOf(utf8.encode('OFXHEADER:100')), FileProblem.notCsv);
      expect(
        problemOf(utf8.encode('!Type:Bank\nD14/12/26')),
        FileProblem.notCsv,
      );
    });

    test('may hold no operation', () {
      expect(problemOf([]), FileProblem.noOperation);
      expect(
        problemOf(utf8.encode('Date;Libellé;Montant\n')),
        FileProblem.noOperation,
      );
      expect(
        problemOf(utf8.encode('Date;Libellé;Montant\n14/12/2026;RIEN;0,00\n')),
        FileProblem.noOperation,
      );
    });

    test('may hold too many', () {
      String fileOf(int count) => [
        'Date;Libellé;Montant',
        for (var i = 0; i < count; i++) '14/12/2026;CARREFOUR;-45,67',
      ].join('\n');
      expect(
        problemOf(utf8.encode(fileOf(ReadStatement.maxLines + 1))),
        FileProblem.tooLong,
      );
      expect(
        read(fileOf(ReadStatement.maxLines)).lines,
        hasLength(ReadStatement.maxLines),
      );
      expect(problemOf(utf8.encode('1\n' * 2500000)), FileProblem.tooLong);
    });

    test('puts the parts of an operation together', () {
      final statement = read(
        'Date;Opération;Montant;Partie;Libellé de la banque\n'
        '2026-12-14;Leclerc;-30,00;1 sur 2;CB LECLERC\n'
        '2026-12-14;Leclerc;-12,50;2 sur 2;CB LECLERC\n'
        '2026-12-13;Solde travaux;-60,00;;VIR SOLDE TRAVAUX\n'
        '2026-12-12;Orphelin;-7,00;2 sur 2;CB ORPHELIN\n',
      );
      expect(linesOf(statement), [
        ('CB LECLERC', -4250),
        ('VIR SOLDE TRAVAUX', -6000),
        ('CB ORPHELIN', -700),
      ]);
      expect(statement.lines.first.number, 1);
      expect(statement.balance, isNull);
      expect(
        linesOf(
          read(
            'Date,Part,Amount,Label\n'
            '2026-12-14,1 of 2,-30.00,LECLERC\n'
            '2026-12-14,2 of 2,-12.50,LECLERC\n',
          ),
        ),
        [('LECLERC', -4250)],
      );
    });

    test('keeps the parts that mean something else', () {
      expect(
        linesOf(
          read(
            'Date;Part;Montant;Libellé\n'
            '14/12/2026;A;-30,00;LECLERC\n'
            '14/12/2026;2 sur 2;-12,50;LECLERC\n',
          ),
        ),
        [('LECLERC', -3000), ('LECLERC', -1250)],
      );
    });

    test('may only lack a column, which can be told by hand', () {
      final statement = read('Date;Libellé;Prix\n14/12/2026;CARREFOUR;45\n');
      expect(statement.lines, isEmpty);
      expect(statement.balance, isNull);
      expect(statement.layout.isComplete, isFalse);
      expect(statement.layout.missing, ColumnKind.amount);
      expect(
        linesOf(
          reader.read(
            statement.table,
            statement.layout.copyWith(
              day: 0,
              label: 1,
              moneyOut: 2,
              moneyIn: 2,
              isReversed: true,
            ),
          ),
        ),
        [('CARREFOUR', -4500)],
      );
    });

    test('lacks the day first, then the amount, then the label', () {
      ColumnKind? missing({int? day, int? out, int? into, int? label}) =>
          StatementLayout(
            day: day,
            moneyOut: out,
            moneyIn: into,
            label: label,
          ).missing;
      expect(missing(), ColumnKind.day);
      expect(missing(day: 0), ColumnKind.amount);
      expect(missing(day: 0, out: 1), ColumnKind.amount);
      expect(missing(day: 0, out: 1, into: 2), ColumnKind.text);
      expect(missing(day: 0, out: 1, into: 2, label: 3), isNull);
    });
  });
}
