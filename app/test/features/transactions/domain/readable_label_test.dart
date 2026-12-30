import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/features/transactions/domain/entities/readable_label.dart';

void main() {
  group('readableLabel', () {
    const labels = {
      // Card payments.
      'CB LIDL 1204 VILLEURBANNE 12/11': 'Lidl Villeurbanne',
      'CARTE 02/11 SHOPC TOULOUSE FR': 'Shopc Toulouse',
      'CARTE PEAGE ESCOTA CB': 'Peage Escota',
      'CARTE 04/11 MERCHANTB CB*2222': 'Merchantb',
      'CB CARREFOUR 12/03 PARIS 15': 'Carrefour Paris 15',
      'PAIEMENT PAR CARTE X4821 BOULANGERIE DU PARC 03/12':
          'Boulangerie du Parc',
      'ACHAT CB SNCF INTERNET 12.11.26': 'SNCF Internet',
      'CB SUMUP *CAFE DES ARTS': 'Cafe des Arts',
      'CB PAYPAL *STEAMGAMES 35314369001': 'PayPal Steamgames',
      'CB H&M LYON': 'H&M Lyon',
      "CB L'OCCITANE 0312": "L'Occitane",
      "CB MCDONALD'S LYON 7": "McDonald's Lyon 7",
      "CB LEVI'S STORE": "Levi's Store",
      'CB SAINT-GOBAIN SA': 'Saint-Gobain',
      // The name of the shop is the one of its website.
      'CB NETFLIX.COM 0312': 'Netflix',
      'CB WWW.SNCF-CONNECT.FR PARIS': 'Sncf-Connect Paris',
      'PRLV SEPA DEEZER COM': 'Deezer',
      // Card payments not booked yet: shop, town and country.
      r'CARREFOUR.FR\MONDEVILLE\ FR': 'Carrefour Mondeville',
      r'ESCOTA\MANDELIEU LA\ FR': 'Escota Mandelieu',
      r'AUTOROUTES DU S\VEDENE\ FR': 'Autoroutes du S Vedene',
      r'AMZN Mktp FR\amazon.fr\               LU': 'Amazon Marketplace',
      r'KIOSK\\ IT': 'Kiosk',
      // Debits and transfers.
      'PRLV EDF': 'EDF',
      'PRLV SEPA MAIF ASSURANCES REF 0012AB34 MANDAT X': 'MAIF Assurances',
      'PRLV SEPA FREE MOBILE RUM FM-2211': 'Free Mobile',
      'VIR SEPA RECU DE DUPONT JEANNE': 'Dupont Jeanne',
      'VIR INST VERS MARTIN ALEX': 'Martin Alex',
      'VIREMENT SEPA EMIS LOYER DECEMBRE': 'Loyer Decembre',
      'AVOIR SUPERMARCHE': 'Avoir Supermarche',
      'RETRAIT DAB LYON 12/11': 'Retrait DAB Lyon',
      // Initials stay in capitals.
      'CB TCL LYON': 'TCL Lyon',
      'PRLV SFR': 'SFR',
      'CB BHV MARAIS': 'BHV Marais',
      // Already readable: left alone.
      'Boulangerie Martin': 'Boulangerie Martin',
      'virement épargne': 'Épargne',
      'CB café de la Gare': 'Café de la Gare',
      // Nothing but the means: better than an empty title.
      'VIR SEPA RECU': 'Vir SEPA Recu',
      '12/11': '12/11',
      '': '',
    };
    for (final MapEntry(key: raw, value: readable) in labels.entries) {
      test('"$raw" reads "$readable"', () {
        expect(readableLabel(raw), readable);
      });
    }

    test('drops the backslashes a bank puts between the words', () {
      expect(
        withoutSeparators(r'ESCOTA\MANDELIEU LA\ FR'),
        'ESCOTA MANDELIEU LA FR',
      );
      expect(withoutSeparators('CB  LIDL'), 'CB  LIDL');
      // Not the shape of a card payment: the words, as they come.
      expect(readableLabel(r'PRLV\NETFLIX'), 'Netflix');
    });

    test('prefers the other party the bank names', () {
      expect(
        readableLabel('PRLV SEPA 0012AB34', counterparty: 'EDF CLIENTS'),
        'EDF Clients',
      );
      expect(readableLabel('CB LIDL', counterparty: '  '), 'Lidl');
    });
  });
}
