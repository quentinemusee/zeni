import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/features/accounts/presentation/bank_syncs_running.dart';

import '../support/bank_files.dart';
import '../support/demo_household.dart';
import '../support/fake_postgrest.dart';
import '../support/fake_supabase.dart';
import '../support/tolerant_goldens.dart';
import '../support/zeni_tester.dart';

/// What the screens look like, compared with the images of `goldens/`.
///
/// After a change that is wanted, take them again and look at each one that
/// moved: `flutter test --update-goldens test/journeys/screens_test.dart`.
void main() {
  setUpAll(() async {
    await loadPhoneFonts();
    useTolerantGoldens();
  });

  void screens(
    String description,
    Future<void> Function(ZeniTester zeni) body, {
    bool signedIn = true,
    Phone phone = Phone.pixel,
    Locale locale = const Locale('fr'),
    Brightness brightness = Brightness.light,
    double textScale = 1,
    DateTime? today,
    FakeSupabase? server,
  }) => testWidgets(description, (tester) async {
    // Tests draw shadows as black boxes, unless told otherwise.
    debugDisableShadows = false;
    try {
      await body(
        await ZeniTester.start(
          tester,
          server: server ?? (today == null ? null : FakeSupabase(today: today)),
          signedIn: signedIn,
          phone: phone,
          locale: locale,
          brightness: brightness,
          textScale: textScale,
        ),
      );
    } finally {
      debugDisableShadows = true;
    }
  });

  screens('sign in', signedIn: false, (zeni) => zeni.screenshot('sign_in'));

  screens(
    'sign in with an address',
    signedIn: false,
    server: FakeSupabase()
      ..emailAccounts['camille@example.org'] = FakeEmailAccount(
        password: 'correct horse battery',
      ),
    (zeni) async {
      await zeni.tap('Continuer avec un e-mail');
      await zeni.screenshot('email_sign_in');
      await zeni.type('Adresse e-mail', 'camille@example.org');
      await zeni.type('Mot de passe', 'pas celui-ci');
      await zeni.tapOn(find.widgetWithText(FilledButton, 'Se connecter'));
      await zeni.screenshot('email_wrong_password');
      await zeni.tap('Créer un compte');
      await zeni.type('Votre nom', 'Camille');
      await zeni.type('Adresse e-mail', 'nouvelle@example.org');
      await zeni.screenshot('email_create');
      await zeni.tap('Créer mon compte');
      await zeni.screenshot('email_confirm_sent');
      await zeni.type("Code de l'e-mail", '000000');
      await zeni.tap('Continuer');
      await zeni.screenshot('email_code_refused');
      await zeni.openLink(zeni.server.mails.last.appLink);
      await zeni.type('Nouveau mot de passe', 'correct horse battery');
      await zeni.tapIcon('Afficher le mot de passe');
      await zeni.screenshot('email_first_password');
      await zeni.tapOn(find.byType(CloseButton));
      await zeni.tapIcon('Profil et paramètres');
      await zeni.tap('Se déconnecter');
      await zeni.tap('Continuer avec un e-mail');
      await zeni.tap('Créer un compte');
      await zeni.type('Votre nom', 'Camille');
      await zeni.type('Adresse e-mail', 'autre@example.org');
      zeni.server.failures['signup'] = const FakePostgrestError(
        'email_address_not_authorized',
        'Not in the team',
      );
      await zeni.tap('Créer mon compte');
      await zeni.screenshot('email_not_sent');
      await zeni.back();
      await zeni.tap(RegExp('^Mot de passe oublié'));
      await zeni.type('Adresse e-mail', 'camille@example.org');
      await zeni.screenshot('email_forgot');
      await zeni.tap('Envoyer le lien');
      await zeni.screenshot('email_reset_sent');
      await zeni.openLink('/dev/auth/reset?code=trop-vieux');
      await zeni.screenshot('email_link_expired');
      await zeni.openLink(zeni.server.mails.last.appLink);
      await zeni.type('Nouveau mot de passe', 'un tout nouveau mot de passe');
      await zeni.screenshot('email_new_password');
      await zeni.tap('Enregistrer');
      // The message leaves.
      await zeni.wait(const Duration(seconds: 11));
      await zeni.tapIcon('Profil et paramètres');
      await zeni.tap('Changer de mot de passe');
      await zeni.screenshot('change_password');
      await zeni.openLink('/dev/auth/reset?code=trop-vieux');
      await zeni.screenshot('email_link_signed_in');
    },
  );

  screens('locked', (zeni) async {
    zeni.deviceAuth.answer = DeviceAuthResult.refused;
    await zeni.relaunch(locks: true);
    await zeni.screenshot('locked');
  });

  screens('home', (zeni) async {
    await zeni.screenshot('home');
    await zeni.tap(RegExp('^Disponible'));
    await zeni.screenshot('available');
    await zeni.back();
    // The 24th, on the left side of the ring.
    final ring = zeni.tester.getRect(find.bySemanticsLabel('Dépenses du mois'));
    await zeni.tester.tapAt(Offset(ring.left + 14, ring.center.dy - 10));
    await zeni.settle();
    await zeni.screenshot('home_ring_turned');
  });

  screens('while the banks answer', (zeni) async {
    final asked = Completer<int>();
    final running = ProviderScope.containerOf(
      zeni.tester.element(find.byType(Scaffold).first),
    ).read(bankSyncsRunningProvider.notifier).track(() => asked.future);
    // The light never rests: no settling meanwhile.
    Future<void> show(String? tab, String name) async {
      if (tab != null) await zeni.tester.tap(find.text(tab).last);
      for (var i = 0; i < 6; i++) {
        await zeni.turn(const Duration(milliseconds: 150));
      }
      await zeni.screenshot(name);
    }

    await show(null, 'loading_home');
    await show('Comptes', 'loading_accounts');
    await show('Opérations', 'loading_transactions');
    await show('Budget', 'loading_budgets');
    asked.complete(0);
    await running;
    await zeni.settle();
  });

  screens('accounts', (zeni) async {
    await zeni.openTab('Comptes');
    await zeni.screenshot('accounts');
    await zeni.tap('Compte courant');
    await zeni.screenshot('account');
  });

  screens('transactions', (zeni) async {
    await zeni.openTab('Opérations');
    await zeni.screenshot('transactions');
    await zeni.tap('Lidl Villeurbanne');
    await zeni.screenshot('transaction');
    await zeni.back();
    await zeni.type('Lidl, > 50 €, novembre…', '> 50 € novembre');
    await zeni.screenshot('search');
    await zeni.tapIcon('Afficher le menu');
    await zeni.screenshot('search_menu');
    await zeni.tap(RegExp('^Exporter ces'));
    await zeni.screenshot('export_done');
  });

  screens('what comes next', (zeni) async {
    await zeni.openTab('Opérations');
    await zeni.tap('À venir');
    await zeni.screenshot('upcoming');
    await zeni.tap(RegExp('prélèvement mensuel'));
    await zeni.screenshot('upcoming_regular');
    await zeni.back();
    await zeni.tap(RegExp('deviné par Zeni'));
    await zeni.screenshot('upcoming_guessed');
    await zeni.tap('Ne plus prévoir');
    await zeni.tap('Prévisions retirées');
    await zeni.screenshot('upcoming_dismissed');
  });

  screens('quick sort', (zeni) async {
    await zeni.tap('8 opérations à trier');
    await zeni.tap('Restaurants');
    await zeni.screenshot('quick_sort');
  });

  screens('categories', (zeni) async {
    await zeni.openTab('Opérations');
    await zeni.tap('Le Comptoir');
    await zeni.tap('Catégorie');
    await zeni.screenshot('category_picker');
    await zeni.tap('Nouvelle catégorie');
    await zeni.screenshot('category_new');
    await zeni.showKeyboard();
    await zeni.screenshot('category_new_keyboard');
    await zeni.showKeyboard(0);
    await zeni.tap('Catégorie principale');
    await zeni.screenshot('category_place');
    await zeni.back();
    await zeni.tap('Icône');
    await zeni.screenshot('category_icons');
    await zeni.type('Chercher une icône', 'voi');
    await zeni.screenshot('category_icon_search');
    await zeni.type('Chercher une icône', 'chien');
    await zeni.screenshot('category_icon_animals');
    await zeni.back();
    await zeni.tapOn(find.bySemanticsLabel('Autre couleur'));
    await zeni.screenshot('category_color');
    await zeni.back();
    await zeni.back();
    await zeni.type('Chercher ou créer une catégorie', 'san');
    await zeni.screenshot('category_search');
    await zeni.back();
    await zeni.back();
    await zeni.tapIcon('Afficher le menu');
    await zeni.tap('Catégories');
    await zeni.tap('Logement');
    await zeni.screenshot('categories');
    await zeni.tap('Énergie');
    await zeni.screenshot('category');
  });

  screens('shared categories', (zeni) async {
    await zeni.tap('Maison');
    await zeni.openTab('Opérations');
    await zeni.tapIcon('Afficher le menu');
    await zeni.tap('Catégories');
    await zeni.tap('Jardin');
    await zeni.screenshot('shared_categories');
    await zeni.tap('Plantes');
    await zeni.see('Ajouter à mes catégories');
    await zeni.screenshot('shared_category');
    await zeni.tap('Ajouter à mes catégories');
    await zeni.screenshot('shared_category_copied');
  });

  screens('budgets', (zeni) async {
    await zeni.openTab('Budget');
    await zeni.screenshot('budgets');
    await zeni.tap('Transport');
    await zeni.screenshot('budget');
    await zeni.tap('Alertes');
    await zeni.screenshot('budget_alerts');
  });

  screens('month over', (zeni) async {
    await zeni.openTab('Budget');
    await zeni.tapIcon('Mois précédent');
    await zeni.screenshot('month_over');
    await zeni.drag(find.text('Par catégorie'), const Offset(0, -500));
    await zeni.screenshot('month_over_end');
    await zeni.tap('Vacances');
    await zeni.screenshot('month_over_category');
  });

  screens('month shares', (zeni) async {
    await zeni.openTab('Budget');
    await zeni.tap('Dépenses par catégorie');
    await zeni.screenshot('month_shares');
  });

  screens('months', (zeni) async {
    await zeni.openTab('Budget');
    await zeni.tap(RegExp('^Un mois vous coûte'));
    await zeni.screenshot('months');
    await zeni.tap('Revenus');
    await zeni.tap('août');
    await zeni.screenshot('months_income');
    await zeni.tap('Dépensé');
    await zeni.drag(find.text('Ce qui a changé'), const Offset(0, -500));
    await zeni.screenshot('months_end');
  });

  screens('months together', (zeni) async {
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tap(RegExp('^Un mois vous coûte'));
    await zeni.drag(find.text('Ce qui a changé'), const Offset(0, -500));
    await zeni.screenshot('months_shared');
  });

  screens('month over together', (zeni) async {
    await zeni.tap('Maison');
    await zeni.openTab('Budget');
    await zeni.tapIcon('Mois précédent');
    await zeni.screenshot('month_over_shared');
  });

  screens('two currencies', server: FakeSupabase()..data.addSwissAccount(), (
    zeni,
  ) async {
    await zeni.tap(RegExp('^Disponible'));
    await zeni.see(RegExp('^Non compté'));
    await zeni.screenshot('currencies_available');
    await zeni.back();
    await zeni.openTab('Comptes');
    await zeni.screenshot('currencies_accounts');
    await zeni.tap('Total en EUR');
    await zeni.screenshot('currencies_converted');
    await zeni.openTab('Opérations');
    await zeni.screenshot('currencies_transactions');
    await zeni.openTab('Budget');
    await zeni.screenshot('currencies_budgets');
    await zeni.tapIcon('Mois précédent');
    await zeni.screenshot('currencies_month_over');
    await zeni.tap(RegExp('^Un mois vous coûte'));
    await zeni.tap('CHF');
    await zeni.screenshot('currencies_months');
  });

  screens(
    'contribution in another currency',
    server: FakeSupabase()..data.addSwissContribution(),
    (zeni) async {
      await zeni.tap('Maison');
      await zeni.tap('Espace partagé');
      await zeni.tap('Contributions');
      await zeni.see(RegExp('Non compté'));
      await zeni.screenshot('currencies_contributions');
    },
  );

  screens('main currency', (zeni) async {
    await zeni.tapIcon('Profil et paramètres');
    await zeni.tap('Devise principale');
    await zeni.screenshot('currency_choice');
    await zeni.tap('CHF');
    await zeni.screenshot('currency_warning');
    await zeni.tap('Changer de devise');
    await zeni.screenshot('currency_chosen');
  });

  screens('first days of a month', today: DateTime(2027, 1, 2), (zeni) async {
    await zeni.see('Décembre est terminé');
    await zeni.screenshot('month_over_home');
    await zeni.tap('Décembre est terminé');
    await zeni.screenshot('month_over_new_year');
  });

  screens('activity', (zeni) async {
    await zeni.tapIcon('Activité, 3 nouveautés');
    await zeni.screenshot('activity');
    await zeni.tapIcon('Choisir mes alertes');
    await zeni.screenshot('alerts');
  });

  screens('silent phone', (zeni) async {
    zeni.pushes.current = PushStatus.off;
    await zeni.relaunch();
    await zeni.see('Ne rien manquer');
    await zeni.screenshot('silent_home');
    await zeni.tapIcon('Profil et paramètres');
    await zeni.tap('Alertes');
    await zeni.screenshot('silent_alerts');
  });

  screens('settings', (zeni) async {
    await zeni.tapIcon('Profil et paramètres');
    await zeni.screenshot('settings');
    await zeni.tap('Début du mois budgétaire');
    await zeni.screenshot('month_start');
    await zeni.back();
    await zeni.tap('Supprimer mon compte');
    await zeni.screenshot('delete_account');
  });

  screens('after a crash', (zeni) async {
    zeni.crashReports.crash();
    await zeni.relaunch();
    await zeni.see('Zeni a rencontré un problème');
    await zeni.screenshot('crash_home');
    await zeni.tapIcon('Profil et paramètres');
    await zeni.see('Envoyer les rapports de plantage');
    await zeni.screenshot('settings_about');
  });

  screens('home screen widget', (zeni) async {
    await zeni.relaunch(locks: true);
    zeni.homeWidget.place();
    await zeni.updateWidget();
    await zeni.see(RegExp('^Montrer vos montants'));
    await zeni.screenshot('widget_home');
    await zeni.tapIcon('Profil et paramètres');
    await zeni.see('Montants sur le widget');
    await zeni.screenshot('settings_widget');
  });

  screens('group', (zeni) async {
    await zeni.tap('Maison');
    await zeni.screenshot('group_home');
    await zeni.tap('Espace partagé');
    await zeni.screenshot('group');
    await zeni.tap('Équilibre');
    await zeni.screenshot('balance');
    zeni.server.data.debtPaidOn = '2026-12-10';
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.see(RegExp('un virement de ce montant'));
    await zeni.screenshot('balance_maybe_paid');
    await zeni.back();
    await zeni.back();
    await zeni.openTab('Comptes');
    await zeni.screenshot('group_accounts');
  });

  screens('contributions', (zeni) async {
    await zeni.tap('Maison');
    await zeni.tap('Compte joint');
    await zeni.screenshot('joint_account');
    await zeni.tap('Contributions');
    await zeni.screenshot('contributions');
    await zeni.tapIcon('Modifier la répartition');
    await zeni.tap('Selon les revenus');
    await zeni.screenshot('income');
    await zeni.tap(RegExp("^D'après vos comptes"));
    await zeni.tap('Enregistrer');
    await zeni.screenshot('contribution_plan');
    await zeni.tap('Proposer au groupe');
    await zeni.screenshot('contributions_asked');
  });

  screens('contributions that wait', (zeni) async {
    // Alex's transfer of December does not tell who sent it, and Camille's
    // did not come.
    final data = zeni.server.data..contributions.clear();
    data.transactions
      ..removeWhere(
        (row) =>
            row['raw_label'] == 'VIR CAMILLE MOREAU' &&
            row['booked_at'] == '2026-12-03',
      )
      ..lastWhere((row) => row['raw_label'] == 'VIR ALEX MARTIN').addAll({
        'raw_label': 'VIR INSTANTANE',
        'normalized_label': 'VIR INSTANTANE',
        'counterparty': null,
        'version': 2,
      });
    data.requests.clear();
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.tap('Maison');
    await zeni.screenshot('contributions_to_do');
    await zeni.tap("Votre contribution n'est pas arrivée");
    await zeni.screenshot('contributions_late');
    data.contributionPlans.clear();
    zeni.realtime.push();
    await zeni.wait(const Duration(seconds: 2));
    await zeni.see(RegExp('^Que verse chacun'));
    await zeni.screenshot('contributions_first');
  });

  screens('import', (zeni) async {
    await zeni.openTab('Comptes');
    await zeni.tap('PEA');
    await zeni.screenshot('account_by_hand');
    await zeni.tap('Importer un fichier');
    await zeni.screenshot('import_help');
    // Kept by hand, and without a word that tells what its numbers are.
    zeni.documents.put(
      'mes frais.csv',
      'Date;Quoi;Prix;Nombre\n'
          '14/12/2026;Place de cinéma;24;2\n'
          '10/12/2026;Librairie;18;1\n'
          '03/12/2026;Coiffeur;32;1\n',
    );
    await zeni.tap('Choisir un fichier');
    await zeni.screenshot('import_unclear');
    await zeni.tap('Prix');
    await zeni.screenshot('import_only_money_in');
    zeni.documents.put('releve.pdf', '%PDF-1.7');
    await zeni.back();
    await zeni.tap('Importer un fichier');
    await zeni.screenshot('import_useless');
  });

  screens(
    'a file without a server',
    server: FakeSupabase()
      ..failures['account_imports'] = const FakePostgrestError('XX000', 'down'),
    (zeni) async {
      zeni.documents.open('releve.csv', bankFiles['BoursoBank']!);
      await zeni.settle();
      await zeni.screenshot('import_not_ready');
    },
  );

  screens('import into a linked account', (zeni) async {
    final known = zeni.server.data.transactions.where(
      (row) =>
          row['account_id'] == DemoHousehold.checking &&
          row['status'] == 'booked' &&
          '${row['booked_at']}'.compareTo('2026-11-20') > 0,
    );
    final file = bankFileOf(
      known,
      others: [
        '12/09/2025;CARTE 11/09/25 LE COMPTOIR DES HALLES CB*1234;-38,50',
        '12/09/2025;PRLV SEPA SPOTIFY FRANCE;-10,99',
        '05/09/2025;VIR SEPA LOYER SEPTEMBRE;-1 050,00',
        '01/09/2025;VIR SEPA SALAIRE NOVA CONSEIL;2 310,00',
        ';SOLDE PRECEDENT;1 204,55',
      ],
    );
    zeni.documents
      ..put('Compte courant 2025.csv', file)
      ..open('Compte courant 2025.csv', file);
    await zeni.settle();
    await zeni.screenshot('import_account');
    await zeni.back();
    await zeni.openTab('Comptes');
    await zeni.tap('Compte courant');
    await zeni.tapIcon('Options du compte');
    await zeni.screenshot('account_options');
    await zeni.tap('Importer un fichier');
    await zeni.screenshot('import');
    await zeni.tap(RegExp('^Déjà dans Zeni'));
    await zeni.screenshot('import_known');
    await zeni.tap('Compte courant 2025.csv');
    await zeni.screenshot('import_columns');
    await zeni.back();
    await zeni.tap("Solde après l'import");
    await zeni.screenshot('import_balance');
    await zeni.back();
    await zeni.tap(RegExp('^Ajouter 4'));
    await zeni.screenshot('import_done');
  });

  screens('invitation', (zeni) async {
    await zeni.openLink('/dev/invite?t=${DemoHousehold.invitationToken}');
    await zeni.screenshot('invitation');
  });

  screens('without a network', (zeni) async {
    await zeni.loseNetwork();
    await zeni.screenshot('offline_home');
    await zeni.openTab('Budget');
    await zeni.tapIcon('Ajouter un objectif');
    await zeni.screenshot('offline_refusal');
  });

  screens('changes kept without a network', (zeni) async {
    await zeni.loseNetwork();
    await zeni.openTab('Opérations');
    await zeni.tapOn(find.text('Decathlon Bron').first);
    await zeni.tap('Catégorie');
    await zeni.tap('Sport');
    await zeni.screenshot('kept_transaction');
    await zeni.back();
    await zeni.screenshot('kept_transactions');
    await zeni.openTab('Comptes');
    await zeni.tap('PEA');
    await zeni.tap('Mettre à jour le solde');
    await zeni.screenshot('kept_balance_form');
    await zeni.type('Solde', '5000');
    await zeni.tap('Enregistrer');
    await zeni.back();
    await zeni.wait(const Duration(seconds: 11));
    await zeni.screenshot('kept_accounts');
    await zeni.tap('2 changements gardés sur ce téléphone');
    await zeni.screenshot('kept_list');
    await zeni.back();
    await zeni.openTab('Accueil');
    await zeni.screenshot('kept_home');
    await zeni.tap('Sans vos derniers changements');
    await zeni.screenshot('kept_figures');
    await zeni.tap('Fermer');
    await zeni.tapIcon('Profil et paramètres');
    await zeni.tap('Se déconnecter');
    await zeni.screenshot('kept_sign_out');
    await zeni.tap('Rester connecté');
    await zeni.back();

    // Someone chose meanwhile: both come back.
    final server = zeni.server;
    server.functions['set_transaction_category']!.run({
      'p_transaction_id': server.data.transactions.firstWhere(
        (row) => '${row['raw_label']}'.contains('DECATHLON'),
      )['id'],
      'p_category_id': DemoHousehold.category(DemoHousehold.meSpace, 'gifts'),
      'p_learn': false,
      'p_apply_to_past': false,
    });
    server.data.accounts.firstWhere(
      (row) => row['name'] == 'PEA',
    )['balance_cents'] = 600000;
    await zeni.findNetwork();
    await zeni.screenshot('returned_cards');
  });

  screens('shared expenses kept without a network', (zeni) async {
    await zeni.loseNetwork();
    await zeni.openTab('Opérations');
    await zeni.type('Lidl, > 50 €, novembre…', 'edf');
    await zeni.tapOn(find.text('EDF Clients').first);
    await zeni.tap('Dépense commune');
    await zeni.tap('Partager');
    await zeni.wait(const Duration(seconds: 11));
    await zeni.screenshot('kept_share');
    await zeni.back();
    await zeni.openTab('Accueil');
    await zeni.tap('Maison');
    await zeni.tap('Régler');
    await zeni.tapOn(find.text('Régler').last);
    await zeni.wait(const Duration(seconds: 11));
    await zeni.screenshot('kept_debt');
    await zeni.tap('2 changements gardés sur ce téléphone');
    await zeni.screenshot('kept_expenses_list');
    await zeni.back();
    await zeni.tap('Espace partagé');
    await zeni.tap('Équilibre');
    await zeni.screenshot('kept_settlement');
    await zeni.back();
    await zeni.back();

    // Both were done meanwhile, otherwise.
    final data = zeni.server.data;
    data
      ..shareExpense(
        data.transactions.lastWhere(
          (row) => '${row['raw_label']}'.contains('EDF'),
        ),
        DemoHousehold.homeSpace,
        DemoHousehold.me,
        part: -1000,
      )
      ..settlements.add({
        ...data.settlements.first,
        'id': 'settlement-2',
        'from_user': DemoHousehold.me,
        'to_user': DemoHousehold.partner,
        'amount_cents': 5353,
      });
    await zeni.findNetwork();
    await zeni.see("L'ajouter aussi");
    await zeni.screenshot('returned_expenses');
  });

  screens('dark', brightness: Brightness.dark, (zeni) async {
    await zeni.screenshot('dark_home');
    await zeni.openTab('Opérations');
    await zeni.screenshot('dark_transactions');
    await zeni.openTab('Budget');
    await zeni.screenshot('dark_budgets');
    await zeni.tap(RegExp('^Un mois vous coûte'));
    await zeni.screenshot('dark_months');
  });

  screens('a small phone', phone: Phone.small, (zeni) async {
    await zeni.screenshot('small_home');
    await zeni.openTab('Budget');
    await zeni.screenshot('small_budgets');
  });

  screens('large texts', textScale: 1.6, (zeni) async {
    await zeni.screenshot('large_home');
    await zeni.openTab('Opérations');
    await zeni.screenshot('large_transactions');
  });

  screens('in English', locale: const Locale('en'), (zeni) async {
    await zeni.screenshot('en_home');
    await zeni.openTab('Budget');
    await zeni.screenshot('en_budgets');
  });
}
