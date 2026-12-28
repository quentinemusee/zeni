/// The same four operations as each bank writes them in its CSV file, from
/// its own habits: names of the columns, signs, days, title and balance. The
/// people, the numbers and the amounts are invented.
///
/// 14 December: 45.67 at Carrefour. 10 December: a salary of 1,850.00.
/// 5 December: a rent of 1,234.56. 3 December: 12.50 at a bakery. The balance
/// is then 2,345.67, unless the bank does not tell it.
library;

/// Every file, by bank.
const Map<String, String> bankFiles = {
  'BoursoBank': _boursoBank,
  'Crédit Agricole': _creditAgricole,
  'BNP Paribas': _bnp,
  'BNP Paribas, with names': _bnpNamed,
  'LCL': _lcl,
  'Société Générale': _societeGenerale,
  'Société Générale, older': _societeGeneraleOlder,
  'Crédit du Nord': _creditDuNord,
  "Caisse d'Épargne": _caisseEpargne,
  "Caisse d'Épargne, older": _caisseEpargneOlder,
  'Banque Populaire': _banquePopulaire,
  'La Banque Postale': _banquePostale,
  'Crédit Mutuel': _creditMutuel,
  'Fortuneo': _fortuneo,
  'N26': _n26,
  'N26, older': _n26Older,
  'Revolut': _revolut,
  'Revolut, in French': _revolutFrench,
  'Revolut, older': _revolutOlder,
  'Wise': _wise,
  'PayPal': _payPal,
  'an American bank': _american,
  'a Swiss bank': _swiss,
  'a bank that goes on below': _below,
  'ING, in Dutch': _ingDutch,
  'Rabobank, without names': _rabobank,
  'Deutsche Bank': _deutscheBank,
};

/// Those that do not tell the balance.
const Set<String> bankFilesWithoutBalance = {
  'Société Générale',
  'Crédit du Nord',
  "Caisse d'Épargne",
  'Banque Populaire',
  'Fortuneo',
  'N26',
  'N26, older',
  'an American bank',
  'ING, in Dutch',
  'Rabobank, without names',
  'Deutsche Bank',
};

/// The file of an account that has the operations [rows] of the fake server,
/// and those of [others], each written `12/10/2025;LABEL;-12,50`.
String bankFileOf(
  Iterable<Map<String, Object?>> rows, {
  List<String> others = const [],
}) => [
  'Date;Libellé;Montant',
  for (final row in rows) ...[
    [
      '${row['booked_at']}'.split('-').reversed.join('/'),
      row['raw_label'],
      _written(row['amount_cents']! as int),
    ].join(';'),
  ],
  ...others,
].join('\n');

String _written(int cents) {
  final digits = '${cents.abs()}'.padLeft(3, '0');
  final units = digits.substring(0, digits.length - 2);
  return '${cents < 0 ? '-' : ''}$units,${digits.substring(units.length)}';
}

const _boursoBank = '''
dateOp;dateVal;label;category;categoryParent;supplierFound;amount;comment;accountNum;accountLabel;accountbalance
2026-12-14;2026-12-14;"CARTE 12/12/26 CARREFOUR LYON CB*1234";"Alimentation";"Vie quotidienne";"carrefour";-45,67;;00040123456;"BoursoBank";2345.67
2026-12-10;2026-12-10;"VIR SEPA SALAIRE NOVA CONSEIL";"Virements reçus";"Virements reçus";"salaire nova";"1 850,00";;00040123456;"BoursoBank";2345.67
2026-12-05;2026-12-05;"PRLV SEPA REGIE DU RHONE LOYER";"Logement";"Logement";"regie du rhone";"-1 234,56";;00040123456;"BoursoBank";2345.67
2026-12-03;2026-12-03;"CARTE 02/12/26 BOULANGERIE DES PENTES CB*1234";"Alimentation";"Vie quotidienne";"boulangerie";-12,50;;00040123456;"BoursoBank";2345.67
''';

const _creditAgricole = '''
Téléchargement du 15/12/2026;

M. DUPONT CAMILLE
Compte de Dépôt carte n° 12345678901;
Solde au 15/12/2026 2 345,67 €

Liste des opérations du compte entre le 01/12/2026 et le 15/12/2026;

Date;Libellé;Débit euros;Crédit euros;
14/12/2026;"PAIEMENT PAR CARTE         
X1234 CARREFOUR LYON 12/12 
";45,67;;
10/12/2026;"VIREMENT EN VOTRE FAVEUR   
SALAIRE NOVA CONSEIL 
";;1 850,00;
05/12/2026;"PRELEVEMENT                
REGIE DU RHONE LOYER 
";1 234,56;;
03/12/2026;"PAIEMENT PAR CARTE         
X1234 BOULANGERIE DES PENTES 02/12 
";12,50;;
''';

const _bnp = '''
Compte de chèques;Compte de chèques;****1234;15/12/2026;;2 345,67
14/12/2026;;;PAIEMENT CB CARREFOUR LYON DU 121226;-45,67
10/12/2026;;;VIR SEPA RECU SALAIRE NOVA CONSEIL;1 850,00
05/12/2026;;;PRLV SEPA REGIE DU RHONE LOYER;-1 234,56
03/12/2026;;;PAIEMENT CB BOULANGERIE DES PENTES DU 021226;-12,50
''';

const _bnpNamed = '''
Compte de chèques;Compte de chèques;****1234;15/12/2026;;2 345,67
Date operation;Libelle court;Type operation;Libelle operation;Montant operation en euro
14/12/2026;PAIEMENT CB;Carte de paiement;PAIEMENT CB CARREFOUR LYON DU 121226;-45,67
10/12/2026;VIR SEPA RECU;Virement;VIR SEPA RECU SALAIRE NOVA CONSEIL;1 850,00
05/12/2026;PRLV SEPA;Prélèvement;PRLV SEPA REGIE DU RHONE LOYER;-1 234,56
03/12/2026;PAIEMENT CB;Carte de paiement;PAIEMENT CB BOULANGERIE DES PENTES DU 021226;-12,50
''';

const _lcl = '''
14/12/2026;-45,67;Carte;;CB  CARREFOUR LYON    12/12/26;0;Divers
10/12/2026;1850,00;Virement;;VIREMENT SALAIRE NOVA CONSEIL;0;Divers
05/12/2026;-1234,56;Prélèvement;;PRLV SEPA REGIE DU RHONE LOYER;0;Divers
03/12/2026;-12,50;Carte;;CB  BOULANGERIE DES PENTES 02/12/26;0;Divers
15/12/2026;2345,67;;01234 567890X
''';

const _societeGenerale = '''
="0012345678";01/12/2026;15/12/2026;
date_comptabilisation;libellé_complet_operation;montant_operation;devise;
14/12/2026;CARTE X1234 12/12 CARREFOUR LYON;-45,67;EUR;
10/12/2026;VIR RECU 1234567890S DE: NOVA CONSEIL MOTIF: SALAIRE;1850,00;EUR;
05/12/2026;PRELEVEMENT EUROPEEN 1234567890 DE: REGIE DU RHONE LOYER;-1234,56;EUR;
03/12/2026;CARTE X1234 02/12 BOULANGERIE DES PENTES;-12,50;EUR;
''';

const _societeGeneraleOlder = '''
="0012345678";01/12/2026;15/12/2026;4;15/12/2026;2345,67 EUR

Date de l'opération;Libellé;Détail de l'écriture;Montant de l'opération;Devise
14/12/2026;CARTE X1234 12/12;CARTE X1234 12/12 CARREFOUR LYON;-45,67;EUR
10/12/2026;VIR RECU 12345678;VIR RECU 1234567890S DE: NOVA CONSEIL MOTIF: SALAIRE;1850,00;EUR
05/12/2026;PRELEVEMENT EUROPE;PRELEVEMENT EUROPEEN 1234567890 DE: REGIE DU RHONE LOYER;-1234,56;EUR
03/12/2026;CARTE X1234 02/12;CARTE X1234 02/12 BOULANGERIE DES PENTES;-12,50;EUR
''';

const _creditDuNord = '''
Date;Nature de l'opération;Débit;Crédit;Devise;Date de valeur;Libellé interbancaire
14/12/2026;CARREFOUR LYON 12/12;-45,67;;EUR;14/12/2026;PAIEMENT D'UNE FACTURE PAR CARTE BANCAIRE
10/12/2026;SALAIRE NOVA CONSEIL;;1 850,00;EUR;10/12/2026;VIREMENT RECU DE L'EMPLOYEUR EN EUROS
05/12/2026;REGIE DU RHONE LOYER;-1 234,56;;EUR;05/12/2026;PRELEVEMENT EUROPEEN DOMICILIE EN FRANCE
03/12/2026;BOULANGERIE DES PENTES;-12,50;;EUR;03/12/2026;PAIEMENT D'UNE FACTURE PAR CARTE BANCAIRE
''';

const _caisseEpargne = '''
Date de comptabilisation;Libelle simplifie;Libelle operation;Reference;Informations complementaires;Type operation;Categorie;Sous categorie;Debit;Credit;Date operation;Date de valeur;Pointage operation
14/12/2026;CARREFOUR;CB CARREFOUR LYON FACT 121226;ABC1234;;Carte bancaire;Alimentation;Hyper/supermarche;-45,67;;12/12/2026;14/12/2026;0
10/12/2026;NOVA CONSEIL;VIR SEPA SALAIRE NOVA CONSEIL;DEF1234;SALAIRE;Virement recu;Revenus;Salaires;;+1850,00;10/12/2026;10/12/2026;0
05/12/2026;REGIE DU RHONE;PRLV REGIE DU RHONE LOYER;GHI1234;;Prelevement;Logement;Loyer;-1234,56;;05/12/2026;05/12/2026;0
03/12/2026;BOULANGERIE;CB BOULANGERIE DES PENTES FACT 021226;JKL1234;;Carte bancaire;Alimentation;Alimentation;-12,50;;02/12/2026;03/12/2026;0
''';

const _caisseEpargneOlder = '''
Code de la banque : 12345;Code de l'agence : 01234;Date de début de téléchargement : 01/12/2026;Date de fin de téléchargement : 14/12/2026;
Numéro de compte : 04123456789;Nom du compte : CPT DEPOT PART.;Devise : EUR;

Solde en fin de période;;;;2345,67
Date;Numéro d'opération;Libellé;Débit;Crédit;Détail;
14/12/26;ABC1234;CB CARREFOUR LYON FACT 121226;-45,67;;;
10/12/26;DEF1234;VIR SEPA SALAIRE NOVA CONSEIL;;1850,00;;
05/12/26;GHI1234;PRLV REGIE DU RHONE LOYER;-1234,56;;;
03/12/26;JKL1234;CB BOULANGERIE DES PENTES FACT 021226;-12,50;;;
Solde en début de période;;;;1788,40
''';

const _banquePopulaire = '''
Compte;Date de comptabilisation;Date opération;Libellé;Référence;Date valeur;Montant
12345678901;14/12/2026;12/12/2026;CB CARREFOUR LYON FACT 121226;ABC1234;14/12/2026;-45,67
12345678901;10/12/2026;10/12/2026;VIR SEPA SALAIRE NOVA CONSEIL;DEF1234;10/12/2026;+1850,00
12345678901;05/12/2026;05/12/2026;PRLV REGIE DU RHONE LOYER;GHI1234;05/12/2026;-1234,56
12345678901;03/12/2026;02/12/2026;CB BOULANGERIE DES PENTES FACT 021226;JKL1234;03/12/2026;-12,50
''';

const _banquePostale = '''
Numéro Compte   ;1234567A020
Type         ;CCP
Compte tenu en  ;euros
Date            ;15/12/2026
Solde (EUROS)   ;2345,67
Solde (FRANCS)  ;15386,59

Date;Libellé;Montant(EUROS);Montant(FRANCS)
14/12/2026;"ACHAT CB CARREFOUR LYON 12.12.26";-45,67;-299,58
10/12/2026;"VIREMENT DE NOVA CONSEIL SALAIRE";1850,00;12135,20
05/12/2026;"PRELEVEMENT DE REGIE DU RHONE LOYER";-1234,56;-8098,18
03/12/2026;"ACHAT CB BOULANGERIE DES PENTES 02.12.26";-12,50;-81,99
''';

const _creditMutuel = '''
Date;Date de valeur;Débit;Crédit;Libellé;Solde
03/12/2026;03/12/2026;-12,50;;PAIEMENT CB 0212 BOULANGERIE DES PENTES;1775,90
05/12/2026;05/12/2026;-1234,56;;PRLV SEPA REGIE DU RHONE LOYER;541,34
10/12/2026;10/12/2026;;1850,00;VIR SALAIRE NOVA CONSEIL;2391,34
14/12/2026;14/12/2026;-45,67;;PAIEMENT CB 1212 CARREFOUR LYON;2345,67
''';

const _fortuneo = '''
Date opération;Date valeur;libellé;Débit;Crédit;
14/12/2026;14/12/2026;CARTE 12/12 CARREFOUR LYON;-45,67;;
10/12/2026;10/12/2026;VIR SALAIRE NOVA CONSEIL;;1 850,00;
05/12/2026;05/12/2026;PRLV REGIE DU RHONE LOYER;-1 234,56;;
03/12/2026;03/12/2026;CARTE 02/12 BOULANGERIE DES PENTES;-12,50;;
''';

const _n26 = '''
"Booking Date","Value Date","Partner Name","Partner Iban",Type,"Payment Reference","Account Name","Amount (EUR)","Original Amount","Original Currency","Exchange Rate"
2026-12-14,2026-12-12,"CARREFOUR LYON",,Presentment,,"Main Account",-45.67,-45.67,EUR,1
2026-12-10,2026-12-10,"NOVA CONSEIL",FR7612345678901234567890123,"Credit Transfer",SALAIRE,"Main Account",1850.0,,,
2026-12-05,2026-12-05,"REGIE DU RHONE",FR7612345678901234567890456,"Direct Debit",LOYER,"Main Account",-1234.56,,,
2026-12-03,2026-12-02,"BOULANGERIE DES PENTES",,Presentment,,"Main Account",-12.5,-12.5,EUR,1
''';

const _n26Older = '''
"Date","Payee","Account number","Transaction type","Payment reference","Category","Amount (EUR)","Amount (Foreign Currency)","Type Foreign Currency","Exchange Rate"
"2026-12-03","BOULANGERIE DES PENTES","","MasterCard Payment","","Food & Groceries","-12.5","-12.5","EUR","1.0"
"2026-12-05","REGIE DU RHONE","FR7612345678901234567890456","Direct Debit","LOYER","Household & Utilities","-1234.56","","",""
"2026-12-10","NOVA CONSEIL","FR7612345678901234567890123","Income","SALAIRE","Income","1850.0","","",""
"2026-12-14","CARREFOUR LYON","","MasterCard Payment","","Food & Groceries","-45.67","-45.67","EUR","1.0"
''';

const _revolut = '''
Type,Product,Started Date,Completed Date,Description,Amount,Fee,Currency,State,Balance
CARD_PAYMENT,Current,2026-12-02 08:12:45,2026-12-03 10:01:22,Boulangerie des Pentes,-12.50,0.00,EUR,COMPLETED,1775.90
TRANSFER,Current,2026-12-05 09:00:00,2026-12-05 09:00:03,To Regie du Rhone loyer,-1234.56,0.00,EUR,COMPLETED,541.34
TOPUP,Current,2026-12-10 07:30:00,2026-12-10 07:30:01,Payment from Nova Conseil,1850.00,0.00,EUR,COMPLETED,2391.34
CARD_PAYMENT,Current,2026-12-12 18:42:11,2026-12-14 04:10:09,Carrefour Lyon,-45.67,0.00,EUR,COMPLETED,2345.67
CARD_PAYMENT,Current,2026-12-13 12:00:00,,Hotel du Lac,-180.00,0.00,EUR,REVERTED,
CARD_PAYMENT,Current,2026-12-15 12:00:00,,Pharmacie Bellecour,-8.40,0.00,EUR,PENDING,
''';

const _revolutFrench = '''
Type,Produit,Date de début,Date de fin,Description,Montant,Frais,Devise,État,Solde
Paiement par carte,Actuel,2026-12-02 08:12:45,2026-12-03 10:01:22,Boulangerie des Pentes,-12.50,0.00,EUR,TERMINÉ,1775.90
Virement,Actuel,2026-12-05 09:00:00,2026-12-05 09:00:03,Régie du Rhône loyer,-1234.56,0.00,EUR,TERMINÉ,541.34
Rechargement,Actuel,2026-12-10 07:30:00,2026-12-10 07:30:01,Nova Conseil,1850.00,0.00,EUR,TERMINÉ,2391.34
Paiement par carte,Actuel,2026-12-12 18:42:11,2026-12-14 04:10:09,Carrefour Lyon,-45.67,0.00,EUR,TERMINÉ,2345.67
Paiement par carte,Actuel,2026-12-15 12:00:00,,Pharmacie Bellecour,-8.40,0.00,EUR,EN ATTENTE,
''';

const _revolutOlder = '''
Completed Date;Description;Paid Out (EUR);Paid In (EUR);Exchange Out;Exchange In;Balance (EUR);Category;Notes
14 Dec 2026;Carrefour Lyon;45.67;;;;2,345.67;Groceries;
10 Dec 2026;Payment from Nova Conseil;;1,850.00;;;2,391.34;Income;
5 Dec 2026;To Regie du Rhone loyer;1,234.56;;;;541.34;Housing;
3 Dec 2026;Boulangerie des Pentes;12.50;;;;1,775.90;Groceries;
''';

const _wise = '''
"TransferWise ID",Date,"Date Time",Amount,Currency,Description,"Payment Reference","Running Balance","Exchange From","Exchange To","Exchange Rate","Payer Name","Payee Name","Payee Account Number",Merchant,"Card Last Four Digits","Card Holder Full Name",Attachment,Note,"Total fees","Exchange To Amount"
CARD-1234567890,14-12-2026,"14-12-2026 04:10:09.123",-45.67,EUR,"Card transaction of 45.67 EUR issued by Carrefour Lyon",,2345.67,,,,,,,"Carrefour Lyon",1234,"Camille Dupont",,,0.00,
TRANSFER-1234567891,10-12-2026,"10-12-2026 07:30:01.456",1850.00,EUR,"Received money from Nova Conseil with reference SALAIRE",SALAIRE,2391.34,,,,"Nova Conseil",,,,,,,,0.00,
TRANSFER-1234567892,05-12-2026,"05-12-2026 09:00:03.789",-1234.56,EUR,"Sent money to Regie du Rhone",LOYER,541.34,,,,,"Regie du Rhone",FR7612345678901234567890456,,,,,,0.00,
CARD-1234567893,03-12-2026,"03-12-2026 10:01:22.012",-12.50,EUR,"Card transaction of 12.50 EUR issued by Boulangerie des Pentes",,1775.90,,,,,,,"Boulangerie des Pentes",1234,"Camille Dupont",,,0.00,
''';

const _payPal = '''
"Date","Heure","Fuseau horaire","Description","Devise","Avant commission","Commission","Net","Solde","Numéro de transaction","Nom","Compte bancaire","Montant de la livraison"
"03/12/2026","10:01:22","Europe/Paris","Paiement Boulangerie des Pentes","EUR","-12,50","0,00","-12,50","1.775,90","1AB23456CD789012E","Boulangerie des Pentes","","0,00"
"05/12/2026","09:00:03","Europe/Paris","Paiement Régie du Rhône loyer","EUR","-1.234,56","0,00","-1.234,56","541,34","2AB23456CD789012E","Régie du Rhône","","0,00"
"10/12/2026","07:30:01","Europe/Paris","Virement de Nova Conseil","EUR","1.850,00","0,00","1.850,00","2.391,34","3AB23456CD789012E","Nova Conseil","","0,00"
"14/12/2026","04:10:09","Europe/Paris","Paiement Carrefour Lyon","EUR","-45,67","0,00","-45,67","2.345,67","4AB23456CD789012E","Carrefour Lyon","","0,00"
''';

const _american = '''
"Transaction Date","Post Date","Description","Category","Type","Amount","Memo"
"12/12/2026","12/14/2026","CARREFOUR LYON","Groceries","Sale","-45.67",""
"12/10/2026","12/10/2026","NOVA CONSEIL PAYROLL","Income","Payment","1,850.00",""
"12/05/2026","12/05/2026","REGIE DU RHONE LOYER","Home","Sale","-1,234.56",""
"12/02/2026","12/03/2026","BOULANGERIE DES PENTES","Groceries","Sale","-12.50",""
''';

const _swiss = '''
Numéro de compte:;="123456789";
Monnaie:;="EUR";

Date;Texte de notification;Crédit en EUR;Débit en EUR;Date valeur;Solde en EUR
14.12.2026;"Achat, 12.12.2026, Carrefour Lyon";;-45.67;14.12.2026;2'345.67
10.12.2026;"Virement de Nova Conseil";1'850.00;;10.12.2026;2'391.34
05.12.2026;"Ordre permanent, Régie du Rhône loyer";;-1'234.56;05.12.2026;541.34
03.12.2026;"Achat, 02.12.2026, Boulangerie des Pentes";;-12.50;03.12.2026;1'775.90
''';

/// The details of each operation follow it, in rows without a day.
const _below = '''
AGENCE LYON;;;;;;
FR41 1234 1234 1234 1234 1234 123;Compte de chèques;;;;;
Solde au;15/12/2026;;;;;
Solde;2345,67;EUR;;;;
;;;;;;
Date;Nature de l'opération;Débit;Crédit;Devise;Date de valeur;Libellé interbancaire
14/12/2026;CARTE X1234 12/12;-45,67;;EUR;14/12/2026;PAIEMENT CARTE
;CARREFOUR LYON;;;;;
10/12/2026;VIR RECU 486453436;;1850,00;EUR;10/12/2026;VIREMENT RECU
;DE: NOVA CONSEIL;;;;;
;MOTIF: SALAIRE;;;;;
05/12/2026;PRELEVEMENT EUROPEEN 12345;-1234,56;;EUR;05/12/2026;PRELEVEMENT
;DE: REGIE DU RHONE LOYER;;;;;
03/12/2026;CARTE X1234 02/12;-12,50;;EUR;03/12/2026;PAIEMENT CARTE
;BOULANGERIE DES PENTES;;;;;
''';

const _ingDutch = '''
"Datum","Naam / Omschrijving","Rekening","Tegenrekening","Code","Af Bij","Bedrag (EUR)","Mutatiesoort","Mededelingen"
"20261214","CARREFOUR LYON","NL12INGB0001234567","","BA","Af","45,67","Betaalautomaat","Pasvolgnr 001 12-12-2026"
"20261210","NOVA CONSEIL","NL12INGB0001234567","FR7612345","OV","Bij","1850,00","Overschrijving","SALAIRE"
"20261205","REGIE DU RHONE","NL12INGB0001234567","FR7645678","IC","Af","1234,56","Incasso","LOYER"
"20261203","BOULANGERIE DES PENTES","NL12INGB0001234567","","BA","Af","12,50","Betaalautomaat","Pasvolgnr 001"
''';

const _rabobank = '''
"NL12RABO0123456789","EUR","20261214","D","45.67","","CARREFOUR LYON","20261214","ba","","Betaalautomaat 12:00","",""
"NL12RABO0123456789","EUR","20261210","C","1850.00","FR761234","NOVA CONSEIL","20261210","cb","","SALAIRE","",""
"NL12RABO0123456789","EUR","20261205","D","1234.56","FR764567","REGIE DU RHONE","20261205","ei","","LOYER","",""
"NL12RABO0123456789","EUR","20261203","D","12.50","","BOULANGERIE DES PENTES","20261203","ba","","Betaalautomaat","",""
''';

const _deutscheBank = '''
Umsätze Girokonto;;;Kundennummer: 100 1234567
01.12.2026 - 15.12.2026
Letzter Kontostand;;;;2.345,67;EUR
Buchungstag;Wert;Umsatzart;Begünstigter / Auftraggeber;Verwendungszweck;IBAN;BIC;Betrag;Soll;Haben;Währung
14.12.2026;14.12.2026;Kartenzahlung;CARREFOUR LYON;CARREFOUR 12.12;;;;-45,67;;EUR
10.12.2026;10.12.2026;SEPA-Gutschrift;NOVA CONSEIL;GEHALT;FR761;ABC;;;1.850,00;EUR
05.12.2026;05.12.2026;SEPA-Lastschrift;REGIE DU RHONE;MIETE;FR762;DEF;;-1.234,56;;EUR
03.12.2026;03.12.2026;Kartenzahlung;BOULANGERIE;BOULANGERIE 02.12;;;;-12,50;;EUR
Kontostand;15.12.2026;;;2.345,67;EUR
''';
