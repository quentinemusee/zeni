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

    test('may have the balance before each operation', () {
      final statement = read(
        '10/12/2026;SALAIRE;-391,99;2150,00\n'
        '14/12/2026;CARREFOUR;1758,01;-23,45\n',
      );
      expect(linesOf(statement), [('SALAIRE', 215000), ('CARREFOUR', -2345)]);
      expect(statement.balance, isNull);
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

    test('may leave a few amounts out of its two columns', () {
      expect(
        linesOf(
          read(
            '14/12/2026;CARREFOUR;45,67;\n'
            '13/12/2026;CARTE OFFERTE;;\n'
            '10/12/2026;SALAIRE;;1850,00\n',
          ),
        ),
        [('CARREFOUR', -4567), ('SALAIRE', 185000)],
      );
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

    test('may be told in the words of the neighbours', () {
      for (final (goesOut, comesIn) in [
        ('S', 'H'),
        ('Soll', 'Haben'),
        ('Af', 'Bij'),
        ('Debet', 'Kredit'),
        ('D', 'K'),
        ('DR', 'CR'),
        ('Dépense', 'Recette'),
      ]) {
        expect(
          linesOf(
            read(
              'Date;Description;Amount;\n'
              '14/12/2026;CARREFOUR;45,67;$goesOut\n'
              '10/12/2026;SALAIRE;1850,00;$comesIn\n',
            ),
          ),
          [('CARREFOUR', -4567), ('SALAIRE', 185000)],
          reason: goesOut,
        );
      }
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
      expect(statement.mostlyBringsMoney, isTrue);
      final turned = reader.read(
        statement.table,
        statement.layout.copyWith(isReversed: true),
      );
      expect(linesOf(turned), [('CARREFOUR', -4567), ('BOULANGERIE', -1250)]);
      expect(turned.mostlyBringsMoney, isFalse);
    });

    test('looks turned round when little money goes out', () {
      // The file of a card, with what paid it.
      String fileOf(int purchases) => [
        'Date;Libellé;Montant',
        '10/12/2026;PRELEVEMENT DU RELEVE;-850,00',
        for (var i = 0; i < purchases; i++) '14/12/2026;ACHAT $i;45,67',
      ].join('\n');
      expect(read(fileOf(3)).mostlyBringsMoney, isFalse);
      expect(read(fileOf(4)).mostlyBringsMoney, isTrue);
      expect(
        read('Date;Libellé;Montant\n10/12/2026;SALAIRE;1850,00')
            .mostlyBringsMoney,
        isFalse,
      );
    });
  });

  group('what the bank takes', () {
    test('is paid on top of the amount when the balance says so', () {
      final statement = read(
        'Completed Date,Description,Amount,Fee,State,Balance\n'
        '2026-12-10,Nova Conseil,500.00,0.00,COMPLETED,512.34\n'
        '2026-12-12,Cash at the station,-300.00,2.00,COMPLETED,210.34\n'
        '2026-12-13,Carrefour,-45.67,0.00,COMPLETED,164.67\n'
        '2026-12-14,Plan,0.00,7.99,COMPLETED,156.68\n',
      );
      expect(linesOf(statement), [
        ('Nova Conseil', 50000),
        ('Cash at the station', -30200),
        ('Carrefour', -4567),
        ('Plan', -799),
      ]);
      expect(statement.balance?.amount, const Money.eur(15668));
    });

    test('is mostly part of the amount already', () {
      for (final row in [
        // The balance falls by the amount alone.
        '2026-12-12,Cash at the station,-302.00,2.00,210.34\n',
        // Nothing tells.
        '2026-12-12,Cash at the station,-302.00,2.00,\n',
      ]) {
        final statement = read(
          'Date,Description,Amount,Fee,Balance\n'
          '2026-12-10,Nova Conseil,500.00,0.00,512.34\n$row',
        );
        expect(statement.layout.fee, isNull);
        expect(linesOf(statement).last, ('Cash at the station', -30200));
      }
    });

    test('is left alone when another column is the amount', () {
      final statement = read(
        'Date,Description,Amount,Fee,Balance,Local amount\n'
        '2026-12-10,Nova Conseil,500.00,0.00,512.34,500.00\n'
        '2026-12-12,Cash at the station,-300.00,2.00,210.34,-250.00\n',
      );
      expect(statement.layout.fee, 3);
      final other = reader.read(
        statement.table,
        statement.layout.copyWith(moneyOut: 5, moneyIn: 5),
      );
      expect(linesOf(other).last, ('Cash at the station', -25000));
    });

    test('makes the amount that moves the balance the right one', () {
      final statement = read(
        'Date;Nom;Montant brut;Commission;Montant net;Solde\n'
        '08/12/2026;Spotify;-9,99;0,00;-9,99;90,01\n'
        '09/12/2026;Claire Roux;1100,00;-3,75;1096,25;1186,26\n',
      );
      expect(linesOf(statement), [('Spotify', -999), ('Claire Roux', 109625)]);
    });
  });

  group('what an operation is', () {
    test('goes on in the rows below it', () {
      final statement = read(
        'Date;Libellé;Montant\n'
        ';REPORT DU MOIS;\n'
        '14/12/2026;CARTE X1234;-45,67\n'
        ';CARREFOUR;\n'
        ';LYON;\n'
        '13/12/2026;OFFERT;0,00\n'
        ';CARTE DE FIDELITE;\n'
        '10/12/2026;SALAIRE;1850,00\n'
        ';;TOTAL\n',
      );
      expect(linesOf(statement), [
        ('CARTE X1234 CARREFOUR LYON', -4567),
        ('SALAIRE', 185000),
      ]);
      // What goes on with a row left out is left out with it.
      expect(
        [for (final (:reason, :text) in statement.skipped) (reason, text)],
        [
          (SkipReason.noDay, 'REPORT DU MOIS'),
          (SkipReason.noAmount, '13/12/2026 · OFFERT · 0,00'),
          (SkipReason.noDay, 'TOTAL'),
        ],
      );
    });

    test('does not go on below when its rows start with it', () {
      final statement = read(
        'Libellé;Date;Montant\n'
        'CARREFOUR;14/12/2026;-45,67\n'
        'Total des dépenses;;\n',
      );
      expect(linesOf(statement), [('CARREFOUR', -4567)]);
      expect(statement.skipped.single.reason, SkipReason.noDay);
    });

    test('is neither the number of an account nor a word that repeats', () {
      const same = 'NL12 BUNQ 0123 4567 89;Paiement par carte bancaire';
      final statement = read(
        '14/12/2026;$same;CARREFOUR;-45,67\n'
        '13/12/2026;$same;BOULANGERIE DES PENTES;-12,50\n'
        '12/12/2026;$same;PHARMACIE;-8,20\n',
      );
      expect(linesOf(statement), [
        ('CARREFOUR', -4567),
        ('BOULANGERIE DES PENTES', -1250),
        ('PHARMACIE', -820),
      ]);
    });

    test('is a number when the file tells nothing else', () {
      expect(
        linesOf(
          read(
            'Date;Référence;Montant\n'
            '14/12/2026;AB12345;-45,67\n'
            '13/12/2026;AB12344;-12,50\n',
          ),
        ),
        [('AB12345', -4567), ('AB12344', -1250)],
      );
    });

    test('is not told by the account of the other party', () {
      final statement = read(
        'Date;Montant;Counterparty;Name;Libellé\n'
        '14/12/2026;-45,67;FR761234;Carrefour;COURSES\n'
        '10/12/2026;1850,00;FR765678;Nova;SALAIRE\n',
      );
      expect(statement.layout.counterparties, [3]);
      expect(linesOf(statement), [('COURSES', -4567), ('SALAIRE', 185000)]);
    });

    test('comes with the name of the other party', () {
      for (final name in [
        'Nom',
        'Counter Party',
        'Nom de la contrepartie',
        'Naam / Omschrijving',
      ]) {
        final statement = read(
          'Date;Montant;$name;Libellé\n'
          '14/12/2026;-45,67;Carrefour;COURSES\n'
          '10/12/2026;1850,00;Nova;SALAIRE\n',
        );
        expect(
          [for (final line in statement.lines) line.counterparty],
          ['Carrefour', 'Nova'],
          reason: name,
        );
      }
    });

    test('does not come with the name of the user', () {
      final statement = read(
        'Date;Montant;Émetteur;Bénéficiaire;Libellé\n'
        '14/12/2026;-45,67;Alex Martin;Carrefour;COURSES\n'
        '13/12/2026;-12,50;Alex Martin;Boulangerie;PAIN\n',
      );
      expect(
        [for (final line in statement.lines) line.counterparty],
        ['Carrefour', 'Boulangerie'],
      );
    });

    test('is its kind when nothing else tells it', () {
      final statement = read(
        'Date;Nom;Type;Net;Numéro de transaction\n'
        '14/12/2026;Spotify;Paiement;-9,99;1AB23456CD789012E\n'
        '14/12/2026;;Virement bancaire;9,99;2AB23456CD789012E\n'
        '13/12/2026;Claire Roux;Paiement mobile;20,00;3AB23456CD789012E\n',
      );
      expect(linesOf(statement), [
        ('Spotify', -999),
        ('Virement bancaire', 999),
        ('Claire Roux', 2000),
      ]);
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

    test('may only tell a balance', () {
      final statement = read(
        'Date;Libellé;Débit;Crédit\n'
        '01/12/2026;SOLDE CREDITEUR AU 01/12/2026;;500,00\n'
        '10/12/2026;SOLDE DE TOUT COMPTE NOVA;;1850,00\n'
        '14/12/2026;CARREFOUR;45,67;\n'
        '15/12/2026;NOUVEAU SOLDE AU 15/12/2026;;2304,33\n',
      );
      expect(linesOf(statement), [
        ('SOLDE DE TOUT COMPTE NOVA', 185000),
        ('CARREFOUR', -4567),
      ]);
      expect(
        [for (final (:reason, text: _) in statement.skipped) reason],
        [SkipReason.balance, SkipReason.balance],
      );
      expect(statement.balance, (
        amount: const Money.eur(230433),
        date: DateTime(2026, 12, 15),
      ));
      for (final label in [
        'Solde initial',
        'ANCIEN SOLDE AU 30.11.26',
        'Ancien solde',
        'Opening balance',
        'BALANCE BROUGHT FORWARD',
        'Anfangssaldo',
        'TOTAL DES MOUVEMENTS',
        'Total débit',
      ]) {
        final statement = read(
          'Date;Libellé;Montant\n'
          '14/12/2026;$label;500,00\n'
          '14/12/2026;CARREFOUR;-45,67\n',
        );
        expect(linesOf(statement), [('CARREFOUR', -4567)], reason: label);
        expect(statement.balance, isNull, reason: label);
      }
    });

    test('is not the one of a shop named after a total', () {
      for (final label in [
        'TOTAL ENERGIES',
        'TOTAL 4821 CHAMBERY',
        'SOLDERIE DU CENTRE',
      ]) {
        final statement = read('Date;Libellé;Montant\n14/12/2026;$label;-9,99');
        expect(linesOf(statement), [(label, -999)]);
      }
    });

    test('may have a cell too many', () {
      final statement = read(
        'Date;Libellé;Montant;Devise\n'
        '14/12/2026;VIR M MARTIN;12;-500,00;EUR\n'
        '13/12/2026;PIZZERIA;-41,00;EUR;\n'
        '12/12/2026;EDF;-89,12;EUR\n',
      );
      expect(linesOf(statement), [('PIZZERIA', -4100), ('EDF', -8912)]);
      expect(statement.skipped.single.reason, SkipReason.shifted);
    });

    test('is not told by a header shorter than the rows', () {
      final statement = read(
        'Date;Libellé;Montant\n'
        '14/12/2026;PIZZERIA;-41,00;EUR\n'
        '13/12/2026;EDF;-89,12;EUR\n'
        '12/12/2026;PAIN;-1,10;\n',
      );
      expect(statement.lines, hasLength(3));
      expect(statement.skipped, isEmpty);
    });

    test('may be of a day that the server refuses', () {
      final statement = read(
        'Date;Libellé;Montant\n'
        '31/12/9999;PRELEVEMENT SANS FIN;-9,99\n'
        '15/03/2028;ECHEANCE PRET;-640,00\n'
        '23/12/2026;LOYER A VENIR;-780,00\n'
        '22/12/2026;ABONNEMENT A VENIR;-9,99\n'
        '14/12/2026;CARREFOUR;-45,67\n'
        '01/01/1970;PREMIER JOUR;-1,00\n'
        '31/12/1969;AVANT TOUT;-2,00\n'
        '13/12/2028;OFFERT;0,00\n',
      );
      expect(linesOf(statement), [
        ('ABONNEMENT A VENIR', -999),
        ('CARREFOUR', -4567),
        ('PREMIER JOUR', -100),
      ]);
      expect(statement.lastDay, DateTime(2026, 12, 22));
      expect(
        [for (final (:reason, :text) in statement.skipped) (reason, text)],
        [
          (SkipReason.farDay, '31/12/9999 · PRELEVEMENT SANS FIN · -9,99'),
          (SkipReason.farDay, '15/03/2028 · ECHEANCE PRET · -640,00'),
          (SkipReason.farDay, '23/12/2026 · LOYER A VENIR · -780,00'),
          (SkipReason.farDay, '31/12/1969 · AVANT TOUT · -2,00'),
          // What is wrong whatever its day is told first.
          (SkipReason.noAmount, '13/12/2028 · OFFERT · 0,00'),
        ],
      );
    });

    test('gives no operation when every day is one the server refuses', () {
      expect(
        problemOf(
          utf8.encode('Date;Libellé;Montant\n15/03/2028;ECHEANCE;-640,00\n'),
        ),
        FileProblem.noOperation,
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

    test('are American when another column says so', () {
      final statement = read(
        'Transaction Date,Post Date,Description,Amount\n'
        '11/28/2026,12/01/2026,Carrefour,-45.67\n'
        '11/11/2026,11/12/2026,Payment,845.10\n',
      );
      expect(statement.firstDay, DateTime(2026, 11, 12));
      expect(statement.lastDay, DateTime(2026, 12));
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
        ';;;TOTAL;-133,87;\n';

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

    test('is not one that gives an IBAN to each payee', () {
      final statement = read(
        'Date;Libellé;Montant;IBAN\n'
        '14/12/2026;CARREFOUR;-45,67;FR761111\n'
        '13/12/2026;LOYER;-900,00;FR7612345\n'
        '12/12/2026;CARREFOUR;-85,00;FR761111\n',
      );
      expect(statement.accounts, isEmpty);
      expect(statement.lines, hasLength(3));
    });
  });

  group('a file that gives accounts one after the other', () {
    const header = 'Date;Libellé;Débit;Crédit\n';
    const text =
        'Téléchargement du 15/12/2026\n'
        'Compte de dépôt n° 12345678901\n'
        'Solde au 15/12/2026 1 734,56 €\n'
        '$header'
        '14/12/2026;CARREFOUR;45,67;\n'
        '13/12/2026;VIREMENT VERS LIVRET A;200,00;\n'
        'Livret A n° 98 765 432 109\n'
        'Solde au 15/12/2026 9 120,00 €\n'
        '$header'
        '13/12/2026;VIREMENT EN VOTRE FAVEUR;;200,00\n';

    test('gives the one with the most operations, and its balance', () {
      final statement = read(text);
      expect(statement.accounts, [
        'Compte de dépôt n° 12345678901',
        'Livret A n° 98 765 432 109',
      ]);
      expect(statement.account, statement.accounts.first);
      expect(linesOf(statement), [
        ('CARREFOUR', -4567),
        ('VIREMENT VERS LIVRET A', -20000),
      ]);
      expect(statement.balance?.amount, const Money.eur(173456));
    });

    test('gives another when asked', () {
      final statement = read(text);
      final other = reader.read(
        statement.table,
        statement.layout,
        account: statement.accounts.last,
      );
      expect(linesOf(other), [('VIREMENT EN VOTRE FAVEUR', 20000)]);
      expect(other.balance?.amount, const Money.eur(912000));
    });

    test('gives the only one that has operations', () {
      final empty = text.substring(text.indexOf('Livret A n°'));
      final last = text.substring(0, text.lastIndexOf('13/12'));
      final first = '${empty.substring(0, empty.lastIndexOf('13/12'))}$last';
      for (final text in [last, first]) {
        final statement = read(text);
        expect(statement.accounts, ['Compte de dépôt n° 12345678901']);
        expect(statement.account, 'Compte de dépôt n° 12345678901');
        expect(statement.lines, hasLength(2));
        expect(statement.balance?.amount, const Money.eur(173456));
      }
    });

    test('is not one that starts a new page', () {
      for (final title in ['', 'Compte de dépôt n° 12345678901\n']) {
        final statement = read(
          'Compte de dépôt n° 12345678901\n'
          '$header'
          '14/12/2026;CARREFOUR;45,67;\n'
          '$title'
          '$header'
          '13/12/2026;BOULANGERIE;12,50;\n',
        );
        expect(statement.accounts, isEmpty);
        expect(linesOf(statement), [
          ('CARREFOUR', -4567),
          ('BOULANGERIE', -1250),
        ]);
      }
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

    test('is of the last day of the title when it has none', () {
      expect(
        balanceOf(
          'Date de comptabilisation à partir de;01/12/2026\n'
          "Date de comptabilisation jusqu'au;15/12/2026\n"
          'Dernier solde;1.734,56 EUR\n'
          'Date;Libellé;Montant\n'
          '14/12/2026;CARREFOUR;-45,67\n',
        ),
        (amount: const Money.eur(173456), date: DateTime(2026, 12, 15)),
      );
    });

    test('is below zero when the file says so in a word', () {
      expect(
        balanceOf(
          'Solde débiteur au 15/12/2026;120,00\n'
          'Date;Libellé;Montant\n'
          '14/12/2026;CARREFOUR;-45,67\n',
        )?.amount,
        const Money.eur(-12000),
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

    test('of operations of the same day is told by all of them', () {
      const header = 'Date;Libellé;Montant;Solde\n';
      // The first two follow each other both ways.
      const rows = [
        '14/12/2026;AMAZON;-10,00;90,00\n',
        '14/12/2026;REMB AMAZON;10,00;100,00\n',
        '14/12/2026;BOULANGERIE;-5,00;95,00\n',
      ];
      for (final text in [rows.join(), rows.reversed.join()]) {
        expect(balanceOf('$header$text')?.amount, const Money.eur(9500));
      }
      // A row without a balance proves nothing.
      expect(
        balanceOf(
          '$header'
          '14/12/2026;AMAZON;-10,00;\n'
          '14/12/2026;REMB AMAZON;10,00;100,00\n'
          '14/12/2026;BOULANGERIE;-5,00;95,00\n',
        )?.amount,
        const Money.eur(9500),
      );
      expect(
        balanceOf(
          '$header'
          '14/12/2026;BOULANGERIE;-5,00;\n'
          '14/12/2026;CARREFOUR;-45,67;100,00\n'
          '14/12/2026;AMAZON;-10,00;145,67\n',
        )?.amount,
        const Money.eur(9500),
      );
    });

    test('of operations of the same day may tell nothing', () {
      const header = 'Date;Libellé;Montant;Solde\n';
      // Either may be the last.
      expect(
        balanceOf(
          '$header'
          '14/12/2026;AMAZON;-10,00;90,00\n'
          '14/12/2026;REMB AMAZON;10,00;100,00\n',
        ),
        isNull,
      );
      expect(
        balanceOf(
          '$header'
          '14/12/2026;AMAZON;-10,00;90,00\n'
          '14/12/2026;CARREFOUR;-45,67;\n'
          '14/12/2026;BOULANGERIE;-5,00;\n',
        ),
        isNull,
      );
      // Neither is.
      expect(
        balanceOf(
          '$header'
          '14/12/2026;AMAZON;-10,00;90,00\n'
          '14/12/2026;BOULANGERIE;-5,00;500,00\n',
        ),
        isNull,
      );
    });

    test('of the day of the file is the same whatever their order', () {
      expect(
        balanceOf(
          'Date;Libellé;Montant;Solde\n'
          '14/12/2026;AMAZON;-10,00;95,00\n'
          '14/12/2026;BOULANGERIE;-5,00;95,00\n',
        ),
        (amount: const Money.eur(9500), date: DateTime(2026, 12, 14)),
      );
    });

    test('is not told by a row that could be an operation', () {
      const header = 'Date,Payee,Amount,Currency,Status\n';
      const others =
          '2026-12-14,Carrefour,-45.67,EUR,Booked\n'
          '2026-12-13,Bakery,-12.50,EUR,Booked\n';
      for (final row in [
        // Not booked yet.
        '2026-12-15,New Balance,-80.00,EUR,Pending\n',
        '2026-12-15,CB SOLDERIE DU CENTRE,-80.00,EUR,Pending\n',
        // In another currency.
        '2026-12-15,NEW BALANCE LONDON,-80.00,GBP,Booked\n',
        // A cell too many.
        '2026-12-15,SOLDERIE,DU CENTRE,-80.00,EUR,Booked\n',
        // No amount.
        '2026-12-15,SOLDE CARTE CADEAU 20.00,0.00,EUR,Booked\n',
        // A day that the server refuses.
        '2028-03-15,SOLDERIE DU CENTRE,-80.00,EUR,Booked\n',
      ]) {
        for (final text in ['$row$others', '$others$row']) {
          final statement = read('$header$text');
          expect(statement.lines, hasLength(2), reason: row);
          expect(statement.skipped, hasLength(1), reason: row);
          expect(statement.balance, isNull, reason: row);
        }
      }
    });

    test('is not told by what goes on below an operation', () {
      final statement = read(
        'Date;Libellé;Débit;Crédit\n'
        '14/12/2026;VIR SEPA M MARTIN;;45,67\n'
        ';REMBOURSEMENT SOLDE FACTURE 45,67;;\n'
        '13/12/2026;OFFERT;0,00;\n'
        ';SOLDE DE LA CARTE 20,00;;\n',
      );
      expect(linesOf(statement), [
        ('VIR SEPA M MARTIN REMBOURSEMENT SOLDE FACTURE 45,67', 4567),
      ]);
      expect(statement.balance, isNull);
    });

    test('is told by the rows that cannot be operations', () {
      // Below the operations, and by the last row, without a word.
      expect(
        balanceOf(
          'Date;Libellé;Montant\n'
          '14/12/2026;CARREFOUR;-45,67\n'
          'Solde au 15/12/2026;;480,00\n',
        ),
        (amount: const Money.eur(48000), date: DateTime(2026, 12, 15)),
      );
      expect(
        balanceOf(
          'Date;Libellé;Montant\n'
          '14/12/2026;CARREFOUR;-45,67\n'
          '15/12/2026;;480,00\n',
        ),
        (amount: const Money.eur(48000), date: DateTime(2026, 12, 15)),
      );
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
