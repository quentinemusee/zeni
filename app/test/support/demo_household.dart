import 'package:zeni/features/budgets/domain/entities/budget_month.dart';

import 'fake_postgrest.dart';

/// The rows of a fictional household, as the server would hold them:
/// Camille (signed in) has two banks and shares a home space with Alex.
///
/// Fourteen months of transactions up to [today], the same on every run.
/// Every name, bank reference and amount is made up.
class DemoHousehold {
  new({required this.today}) {
    _spaces();
    _accounts();
    _categories(meSpace);
    _categories(homeSpace);
    _categoriesOfAlex();
    _personalHistory();
    _homeHistory();
    _budgets();
    _provisions();
    _sharing();
    _inbox();
  }

  static const me = 'user-camille';
  static const partner = 'user-alex';
  static const meSpace = 'space-me';
  static const homeSpace = 'space-home';
  static const partnerSpace = 'space-alex';

  static const checking = 'acc-checking';
  static const card = 'acc-card';
  static const online = 'acc-online';
  static const livret = 'acc-livret';
  static const pea = 'acc-pea';
  static const joint = 'acc-joint';
  static const partnerAccount = 'acc-partner';

  /// The account in francs that [addSwissAccount] gives to Camille.
  static const swiss = 'acc-swiss';

  /// The token of the invitation to « Maison ».
  static final String invitationToken = 'c0ffee42' * 8;

  static const mainBank = 'conn-main';
  static const onlineBank = 'conn-online';
  static const partnerBank = 'conn-partner';

  /// The server's current date.
  final DateTime today;

  /// How many units of each currency a euro is worth.
  final Map<Object?, double> exchangeRates = {'EUR': 1, 'CHF': 0.921};

  final List<Row> profiles = [
    {
      'id': me,
      'display_name': 'Camille Moreau',
      'avatar_url': null,
      'locale': null,
      'monthly_income_cents': null,
      'income_visible': false,
    },
  ];
  final List<Row> spaces = [];

  /// The income of the others is only there if they show it; Camille's is in
  /// their profile.
  final List<Row> members = [];
  final List<Row> accounts = [];
  final List<Row> connections = [];
  final List<Row> categories = [];
  final List<Row> transactions = [];
  final List<Row> splits = [];
  final List<Row> rules = [];

  /// `budget_id, space_id, category_id, versions`: what the limit is worth
  /// from each month on, `valid_from, amount_cents, rollover`, oldest first;
  /// without an amount, it ends there.
  final List<Row> budgets = [];

  /// `goal_id, space_id, kind, name, target_cents, due_on, account_id,
  /// saved_cents`.
  final List<Row> goals = [];

  /// `provision_id, space_id, name, amount_cents, category_id, due_dates,
  /// signature`.
  final List<Row> provisions = [];
  final List<Row> provisionMatches = [];

  /// What the members stopped expecting: the take-away of the Fridays, that
  /// « Maison » once took for a bill.
  late final List<Row> ignoredSeries = [
    {
      'space_id': homeSpace,
      'signature': 'PIZZA DEL ARTE',
      'direction': -1,
      'currency': 'EUR',
      'created_at': '${day(today)}T10:00:00Z',
    },
  ];
  final List<Row> requests = [];
  final List<Row> visibilities = [];
  final List<Row> accountSources = [];
  final List<Row> sharedExpenses = [];
  final List<Row> settlements = [];

  /// The day of a transfer of Camille, on an account the group does not see,
  /// that may have paid what is owed; `null` without one.
  String? debtPaidOn;

  /// `space_id, valid_from, mode, need_cents, computed_cents, currency,
  /// due_day, shares`: what the members agreed to pay, from each month on.
  final List<Row> contributionPlans = [];

  /// `transaction_id, space_id, user_id, source`: who sent a transfer to a
  /// joint account.
  final List<Row> contributions = [];

  /// What files brought to the accounts, the last import first.
  final List<Row> imports = [];
  final List<Row> invitations = [];
  final List<Row> notifications = [];

  /// What Camille wants to be told.
  final List<Row> notificationSettings = [
    {
      'user_id': me,
      'discreet': false,
      'budget_alerts': true,
      'consent_reminders': true,
      'change_requests': true,
      'applied_changes': true,
      'new_subscriptions': true,
      'large_expense_cents': 50000,
      'contribution_reminders': true,
      'monthly_summaries': true,
    },
  ];

  /// Those of every budget, then of the one that has its own.
  final List<Row> alertThresholds = [
    {
      'user_id': me,
      'budget_id': null,
      'percents': [80, 100],
    },
    {
      'user_id': me,
      'budget_id': 'budget-transport',
      'percents': [100],
    },
  ];

  /// The spaces whose budgets stay silent.
  final List<Row> mutedSpaces = [];

  /// Nothing about Camille is left: « Maison » goes on without them, out of
  /// the app's sight.
  void forgetCamille() {
    for (final rows in [
      profiles,
      spaces,
      members,
      accounts,
      connections,
      categories,
      transactions,
      splits,
      rules,
      budgets,
      goals,
      provisions,
      provisionMatches,
      ignoredSeries,
      requests,
      visibilities,
      accountSources,
      sharedExpenses,
      settlements,
      contributionPlans,
      contributions,
      invitations,
      notifications,
      notificationSettings,
      alertThresholds,
      mutedSpaces,
    ]) {
      rows.clear();
    }
  }

  /// What a first sign-in creates.
  void welcomeCamille() {
    profiles.add({
      'id': me,
      'display_name': 'Camille Moreau',
      'avatar_url': null,
      'locale': null,
      'monthly_income_cents': null,
      'income_visible': false,
    });
    spaces.add({
      'id': meSpace,
      'kind': 'personal',
      'name': null,
      'budget_month_start_day': 1,
      'main_currency': 'EUR',
      'main_currency_chosen': false,
      'combined_view': false,
      'shared_expense_mode': 'common_balanced',
      'expense_split': null,
    });
    _categories(meSpace);
    notificationSettings.add({
      'user_id': me,
      'discreet': false,
      'budget_alerts': true,
      'consent_reminders': true,
      'change_requests': true,
      'applied_changes': true,
      'new_subscriptions': true,
      'large_expense_cents': null,
      'contribution_reminders': true,
      'monthly_summaries': true,
    });
    alertThresholds.add({
      'user_id': me,
      'budget_id': null,
      'percents': [80, 100],
    });
  }

  /// Camille also works in Geneva: a current account in francs, kept by
  /// hand, with what comes in and goes out of it each month. Nothing of it
  /// is ever converted.
  void addSwissAccount() {
    accounts.add({
      'id': swiss,
      'owner_space_id': meSpace,
      'connection_id': null,
      'kind': 'checking',
      'name': 'Compte suisse',
      'institution_name': 'Banque du Léman',
      'iban_masked': null,
      'currency': 'CHF',
      'balance_cents': 245000,
      'balance_at': '${day(today)}T07:40:00Z',
      'expected_balance_cents': null,
      'is_card': false,
    });
    for (final month in months) {
      _add(month, 3, swiss, 'VIR HONORAIRES ATELIER CAROUGE', 80000, 'income');
      _add(month, 9, swiss, 'CB MIGROS GENEVE', -12000, 'groceries');
      _add(month, 15, swiss, 'CB CFF BILLET', -4500, 'public_transport');
      _add(month, 20, swiss, 'PRLV SWISSCOM', -6000, 'internet_phone');
    }
  }

  /// Alex paid 800 francs into a second joint account, in Geneva: no part of
  /// the group is in francs.
  void addSwissContribution() {
    accounts.add({
      ...accounts.firstWhere((row) => row['id'] == 'acc-joint'),
      'id': 'acc-joint-swiss',
      'connection_id': null,
      'name': 'Commun Genève',
      'iban_masked': null,
      'currency': 'CHF',
      'balance_cents': 80000,
    });
    addTransaction(
      'received-swiss',
      'acc-joint-swiss',
      DateTime(today.year, today.month, 4),
      'VIR ALEX MARTIN GENEVE',
      80000,
      'income',
    );
  }

  /// The default category [key] of [space].
  static String category(String space, String key) => '$space/$key';

  /// `2026-12-05`.
  static String day(DateTime date) =>
      '${date.year}-${'${date.month}'.padLeft(2, '0')}-'
      '${'${date.day}'.padLeft(2, '0')}';

  /// The same rules as `public.normalize_label`, for the labels used here.
  static String normalize(String label) => label
      .toUpperCase()
      .replaceAll(RegExp('[ÉÈÊË]'), 'E')
      .replaceAll(RegExp('[ÀÂÄ]'), 'A')
      .replaceAll(RegExp('[ÔÖ]'), 'O')
      .replaceAll('Ç', 'C')
      .replaceAll(RegExp('[^A-Z0-9&]+'), ' ')
      .replaceAll(RegExp('(^| )[A-Z&]*[0-9][A-Z0-9&]*'), ' ')
      .replaceAll(RegExp(' +'), ' ')
      .trim();

  void _spaces() {
    spaces.addAll([
      {
        'id': meSpace,
        'kind': 'personal',
        'name': null,
        'budget_month_start_day': 1,
        'main_currency': 'EUR',
        'main_currency_chosen': false,
        'combined_view': false,
        'shared_expense_mode': 'common_balanced',
        'expense_split': null,
      },
      {
        'id': homeSpace,
        'kind': 'shared',
        'name': 'Maison',
        'budget_month_start_day': 1,
        'main_currency': 'EUR',
        'main_currency_chosen': false,
        'combined_view': false,
        'shared_expense_mode': 'common_balanced',
        'expense_split': null,
      },
    ]);
    members.addAll([
      {
        'space_id': homeSpace,
        'user_id': me,
        'display_name': 'Camille Moreau',
        'avatar_url': null,
        'role': 'owner',
        'trust_all': false,
        'joined_at': '2026-02-01T10:00:00Z',
      },
      {
        'space_id': homeSpace,
        'user_id': partner,
        'display_name': 'Alex Martin',
        'avatar_url': null,
        'role': 'member',
        'trust_all': false,
        'joined_at': '2026-02-01T10:05:00Z',
        'monthly_income_cents': 160000,
      },
    ]);
  }

  void _accounts() {
    final syncedAt = '${day(today)}T07:40:00Z';
    connections.addAll([
      {
        'id': mainBank,
        'institution_name': 'Banque des Alpes',
        'institution_country': 'FR',
        'consent_expires_at': '2027-03-08T09:00:00Z',
        'status': 'active',
        'last_synced_at': syncedAt,
      },
      {
        'id': onlineBank,
        'institution_name': 'Néo Banque',
        'institution_country': 'FR',
        'consent_expires_at':
            '${day(today.add(const Duration(days: 5)))}T09:00:00Z',
        'status': 'active',
        'last_synced_at': syncedAt,
      },
    ]);
    Row account(
      String id,
      String space,
      String kind,
      String name,
      int cents, {
      String? connection,
      String? bank,
      String? iban,
      int? expected,
      bool isCard = false,
    }) => {
      'id': id,
      'owner_space_id': space,
      'connection_id': connection,
      'kind': kind,
      'name': name,
      'institution_name': bank,
      'iban_masked': iban,
      'currency': 'EUR',
      'balance_cents': cents,
      'balance_at': syncedAt,
      'expected_balance_cents': expected,
      'is_card': isCard,
    };
    accounts.addAll([
      account(
        checking,
        meSpace,
        'checking',
        'Compte courant',
        184632,
        connection: mainBank,
        bank: 'Banque des Alpes',
        iban: 'FR76 •••• 4821',
        expected: 178292,
      ),
      account(
        card,
        meSpace,
        'checking',
        'Carte Visa',
        0,
        connection: mainBank,
        bank: 'Banque des Alpes',
        isCard: true,
      ),
      account(
        online,
        meSpace,
        'checking',
        'Compte en ligne',
        41218,
        connection: onlineBank,
        bank: 'Néo Banque',
        iban: 'FR76 •••• 0917',
      ),
      account(
        livret,
        meSpace,
        'savings',
        'Livret A',
        825000,
        connection: onlineBank,
        bank: 'Néo Banque',
        iban: 'FR76 •••• 5530',
      ),
      account(pea, meSpace, 'investment', 'PEA', 563210, bank: 'Bourse & Co'),
      account(
        joint,
        homeSpace,
        'checking',
        'Compte joint',
        118734,
        connection: mainBank,
        bank: 'Banque des Alpes',
        iban: 'FR76 •••• 3306',
      ),
      account(
        partnerAccount,
        partnerSpace,
        'checking',
        'Compte Alex',
        93450,
        connection: partnerBank,
        bank: 'Caisse du Rhône',
      ),
    ]);
  }

  static const _defaults = <(String, String?, String, String?)>[
    ('income', null, 'payments', 'income'),
    ('savings', null, 'savings', 'savings'),
    ('transfer', null, 'sync_alt', 'transfer'),
    ('uncategorized', null, 'help_outline', 'uncategorized'),
    ('housing', null, 'home', null),
    ('food', null, 'restaurant', null),
    ('transport', null, 'directions_car', null),
    ('health', null, 'medical_services', null),
    ('leisure', null, 'sports_esports', null),
    ('shopping', null, 'shopping_bag', null),
    ('finance', null, 'account_balance', null),
    ('education', null, 'school', null),
    ('cash', null, 'local_atm', null),
    ('other', null, 'category', null),
    ('rent', 'housing', 'key', null),
    ('energy', 'housing', 'bolt', null),
    ('internet_phone', 'housing', 'wifi', null),
    ('home_insurance', 'housing', 'shield', null),
    ('home_maintenance', 'housing', 'handyman', null),
    ('groceries', 'food', 'shopping_cart', null),
    ('restaurants', 'food', 'restaurant', null),
    ('fuel', 'transport', 'local_gas_station', null),
    ('tolls_parking', 'transport', 'local_parking', null),
    ('public_transport', 'transport', 'directions_bus', null),
    ('train_plane', 'transport', 'train', null),
    ('vehicle_insurance', 'transport', 'shield', null),
    ('doctor', 'health', 'local_hospital', null),
    ('pharmacy', 'health', 'local_pharmacy', null),
    ('outings', 'leisure', 'local_activity', null),
    ('sport', 'leisure', 'fitness_center', null),
    ('holidays', 'leisure', 'beach_access', null),
    ('subscriptions', 'leisure', 'subscriptions', null),
    ('culture', 'leisure', 'menu_book', null),
    ('clothing', 'shopping', 'checkroom', null),
    ('electronics', 'shopping', 'devices', null),
    ('home_goods', 'shopping', 'chair', null),
    ('gifts', 'shopping', 'card_giftcard', null),
    ('bank_fees', 'finance', 'receipt_long', null),
    ('taxes', 'finance', 'gavel', null),
  ];

  /// The colour of each group of the default list, which its subcategories
  /// take.
  static const _groupColors = {
    'housing': '#1E88E5',
    'food': '#FB8C00',
    'transport': '#5E35B1',
    'health': '#E53935',
    'leisure': '#D81B60',
    'shopping': '#8E24AA',
    'finance': '#00897B',
    'education': '#3949AB',
    'cash': '#6D4C41',
    'other': '#757575',
  };

  void _categories(String space) {
    for (final (index, (key, parent, icon, system)) in _defaults.indexed) {
      categories.add({
        'id': category(space, key),
        'space_id': space,
        'parent_id': parent == null ? null : category(space, parent),
        'name_key': key,
        'name': null,
        'icon': icon,
        'color': _groupColors[parent ?? key],
        'system_kind': system,
        'position': index,
        'hidden': false,
        'created_by': null,
      });
    }
  }

  /// What Alex added to the categories of « Maison ».
  void _categoriesOfAlex() {
    const added = [
      ('Jardin', null, 'park'),
      ('Plantes', 'Jardin', 'spa'),
      ('Outils', 'Jardin', 'handyman'),
    ];
    for (final (index, (name, parent, icon)) in added.indexed) {
      categories.add({
        'id': category(homeSpace, name),
        'space_id': homeSpace,
        'parent_id': parent == null ? null : category(homeSpace, parent),
        'name_key': null,
        'name': name,
        'icon': icon,
        'color': '#43A047',
        'system_kind': null,
        'position': _defaults.length + index,
        'hidden': false,
        'created_by': partner,
      });
    }
  }

  /// Adds a transaction; [key] is its category key.
  Row addTransaction(
    String id,
    String account,
    DateTime date,
    String label,
    int cents,
    String key, {
    String? counterparty,
    bool pending = false,
    bool manual = false,
    String? pairId,
  }) {
    final space =
        accounts.firstWhere((row) => row['id'] == account)['owner_space_id']!
            as String;
    final categoryId = category(space, key);
    final row = <String, Object?>{
      'id': id,
      'account_id': account,
      'space_id': space,
      'booked_at': day(date),
      'amount_cents': cents,
      'currency': accounts.firstWhere(
        (row) => row['id'] == account,
      )['currency'],
      'raw_label': label,
      'normalized_label': normalize(label),
      'counterparty': counterparty,
      'status': pending ? 'pending' : 'booked',
      'transfer_pair_id': pairId,
      'split_count': 1,
      'category_id': categoryId,
      'manually_categorized': manual,
      'version': 1,
      'shared_space_id': null,
      'paid_by': null,
    };
    transactions.add(row);
    addSplit(row, space, categoryId, cents);
    return row;
  }

  /// Puts [cents] of the transaction [row] in [categoryId] of [space].
  void addSplit(Row row, Object? space, Object? categoryId, int cents) =>
      splits.add({
        'id': 'split-${row['id']}-${splits.length}',
        'transaction_id': row['id'],
        'space_id': space,
        'category_id': categoryId,
        'amount_cents': cents,
      });

  /// Tells in the transaction [row] what its parts are, as `v_transactions`
  /// does.
  void countSplits(Row row) {
    final parts = [
      for (final split in splits)
        if (split['transaction_id'] == row['id']) split,
    ];
    row['split_count'] = parts.length;
    row['category_id'] = parts.length == 1 ? parts.single['category_id'] : null;
  }

  /// The category of [space] that goes with [categoryId] of another space.
  String matchingCategory(String space, Object? categoryId) {
    final match = category(space, '$categoryId'.split('/').last);
    return categories.any((row) => row['id'] == match)
        ? match
        : category(space, 'uncategorized');
  }

  /// The months shown, oldest first, the current one last.
  List<BudgetMonth> get months {
    var month = BudgetMonth(today.year, today.month);
    final result = [month];
    for (var i = 0; i < 13; i++) {
      result.insert(0, month = month.previous);
    }
    return result;
  }

  void _add(
    BudgetMonth month,
    int dayOfMonth,
    String account,
    String label,
    int cents,
    String key, {
    String? counterparty,
    String suffix = '',
    bool manual = false,
    String? pairId,
  }) {
    final date = DateTime(month.year, month.month, dayOfMonth);
    if (date.isAfter(today)) return;
    final slug = normalize(label).toLowerCase().replaceAll(' ', '-');
    addTransaction(
      '${day(date)}-$slug$suffix',
      account,
      date,
      label,
      cents,
      key,
      counterparty: counterparty,
      manual: manual,
      pairId: pairId,
    );
  }

  /// A small variation of [cents], the same on every run.
  static int _vary(int cents, int seed, [int percent = 25]) {
    final wave = (seed * 7919 + cents * 31) % (2 * percent + 1) - percent;
    return cents + cents * wave ~/ 100;
  }

  void _personalHistory() {
    for (final (i, month) in months.indexed) {
      String at(int day) =>
          '${'$day'.padLeft(2, '0')}/${'${month.month}'.padLeft(2, '0')}';

      _add(
        month,
        28,
        checking,
        'VIR SEPA ATELIER NOVELIS SALAIRE',
        i == 7 ? 310000 : 245000,
        'income',
        counterparty: 'Atelier Novelis',
      );
      _add(
        month,
        5,
        checking,
        'PRLV SEPA REGIE DU RHONE LOYER',
        -78000,
        'rent',
        counterparty: 'Régie du Rhône',
      );
      _add(month, 8, checking, 'PRLV SEPA EDF CLIENTS', -6490, 'energy');
      _add(
        month,
        12,
        checking,
        'PRLV SEPA FREE MOBILE',
        -1999,
        'internet_phone',
      );
      _add(
        month,
        20,
        checking,
        'PRLV SEPA MAIF ASSURANCES',
        -4230,
        'home_insurance',
      );
      _add(
        month,
        1,
        checking,
        'CB TCL LYON ${at(1)}',
        -6700,
        'public_transport',
      );
      _add(month, 10, checking, 'PRLV SEPA SALLE DU PARC', -2990, 'sport');
      _add(month, 17, online, 'PRLV NETFLIX COM', -1349, 'subscriptions');
      _add(month, 21, online, 'PRLV SPOTIFY', -1112, 'subscriptions');

      // The monthly transfer to the savings account, both legs.
      final transferDay = DateTime(month.year, month.month, 2);
      if (!transferDay.isAfter(today)) {
        final out = '${day(transferDay)}-livret-out';
        final into = '${day(transferDay)}-livret-in';
        addTransaction(
          out,
          checking,
          transferDay,
          'VIR LIVRET A',
          -20000,
          'transfer',
          pairId: into,
        );
        addTransaction(
          into,
          livret,
          transferDay,
          'VIR DE COMPTE COURANT',
          20000,
          'transfer',
          pairId: out,
        );
      }

      for (final (week, groceriesDay) in const [
        3,
        7,
        11,
        14,
        18,
        23,
        27,
      ].indexed) {
        final seed = i * 10 + week;
        _add(
          month,
          groceriesDay,
          week.isEven ? checking : online,
          week.isEven
              ? 'CB CARREFOUR MARKET LYON ${at(groceriesDay)}'
              : 'CB LIDL 1204 VILLEURBANNE ${at(groceriesDay)}',
          -_vary(week.isEven ? 5480 : 3260, seed),
          'groceries',
        );
      }
      for (final (n, d) in const [4, 9, 13, 19, 24, 30].indexed) {
        if (d > DateTime(month.year, month.month + 1, 0).day) continue;
        _add(
          month,
          d,
          checking,
          'CB BOULANGERIE DES PENTES ${at(d)}',
          -_vary(740, i * 6 + n, 40),
          'groceries',
        );
      }
      for (final (n, (d, name)) in const [
        (6, 'LE BOUCHON DES CARNOTS'),
        (13, 'PIZZERIA NAPOLI'),
        (22, 'SUSHI WAKO'),
      ].indexed) {
        _add(
          month,
          d,
          online,
          'CB $name LYON ${at(d)}',
          -_vary(3150, i * 3 + n),
          'restaurants',
        );
      }
      if (i.isEven) {
        _add(
          month,
          15,
          checking,
          'CB SNCF CONNECT ${at(15)}',
          -_vary(7400, i, 45),
          'train_plane',
          counterparty: 'SNCF Connect',
        );
      }
      if (i % 3 == 0) {
        _add(
          month,
          9,
          checking,
          'CB PHARMACIE BELLECOUR ${at(9)}',
          -1860,
          'pharmacy',
        );
        _add(
          month,
          16,
          online,
          'CB FNAC PART DIEU ${at(16)}',
          -_vary(5990, i, 40),
          'culture',
        );
      }
      if (i % 4 == 1) {
        _add(month, 12, checking, 'CB DR LEROY ${at(12)}', -3000, 'doctor');
        _add(
          month,
          14,
          checking,
          'VIR CPAM DU RHONE',
          2100,
          'health',
          counterparty: 'CPAM du Rhône',
        );
      }
      if (month.month == 8) {
        _add(
          month,
          4,
          checking,
          'CB CAMPING DES PINS ${at(4)}',
          -42000,
          'holidays',
        );
        _add(month, 11, online, 'CB SURF SCHOOL ${at(11)}', -12000, 'holidays');
      }
    }

    // What the bank labels do not say: still to sort.
    final month = BudgetMonth(today.year, today.month);
    for (final (n, d) in const [2, 9, 15].indexed) {
      _add(
        month,
        d,
        checking,
        'CB ZETTLE LE COMPTOIR',
        -_vary(1450, n, 30),
        'uncategorized',
        suffix: '-$n',
      );
    }
    _add(
      month,
      6,
      online,
      'CB SUMUP MARCHE ST ANTOINE',
      -2350,
      'uncategorized',
    );
    _add(
      month,
      8,
      checking,
      'VIR INST LEA BERNARD',
      4500,
      'uncategorized',
      counterparty: 'Léa Bernard',
    );
    _add(month, 11, online, 'PRLV SEPA HELLOASSO', -2500, 'uncategorized');
    _add(
      month,
      13,
      checking,
      'CB CARREFOUR DRIVE ECULLY',
      -8214,
      'uncategorized',
    );
    _add(month, 14, checking, 'CB DECATHLON BRON', -7499, 'uncategorized');

    addTransaction(
      'pending-fuel',
      checking,
      today,
      'CB TOTALENERGIES LYON',
      -6340,
      'fuel',
      pending: true,
    );

    rules.addAll([
      {
        'id': 'rule-1',
        'space_id': meSpace,
        'match_kind': 'contains',
        'pattern': 'CARREFOUR MARKET',
        'category_id': category(meSpace, 'groceries'),
        'hits': 12,
      },
      {
        'id': 'rule-2',
        'space_id': meSpace,
        'match_kind': 'exact',
        'pattern': 'PRLV SEPA EDF CLIENTS',
        'category_id': category(meSpace, 'energy'),
        'hits': 3,
      },
    ]);
  }

  void _homeHistory() {
    for (final (i, month) in months.indexed) {
      if (month.compareTo(BudgetMonth(2026, 2)) < 0) continue;
      String at(int day) =>
          '${'$day'.padLeft(2, '0')}/${'${month.month}'.padLeft(2, '0')}';
      _add(
        month,
        3,
        joint,
        'VIR CAMILLE MOREAU',
        50000,
        'income',
        counterparty: 'Camille Moreau',
      );
      _add(
        month,
        3,
        joint,
        'VIR ALEX MARTIN',
        50000,
        'income',
        counterparty: 'Alex Martin',
      );
      _add(
        month,
        15,
        joint,
        'PRLV SEPA FREE HAUT DEBIT',
        -3499,
        'internet_phone',
      );
      _add(month, 18, joint, 'PRLV SEPA VEOLIA EAU', -2780, 'housing');
      for (final (n, d) in const [2, 9, 16, 22, 29].indexed) {
        if (d > DateTime(month.year, month.month + 1, 0).day) continue;
        _add(
          month,
          d,
          joint,
          'CB GRAND FRAIS LYON ${at(d)}',
          -_vary(6120, i * 5 + n),
          'groceries',
        );
      }
      _add(
        month,
        20,
        joint,
        'CB LEROY MERLIN BRON ${at(20)}',
        -_vary(4800, i, 60),
        'home_maintenance',
      );
    }
  }

  void _budgets() {
    final since = day(DateTime(today.year, today.month - 3));
    Row budget(
      String id,
      String space,
      String? key,
      int cents, {
      bool rollover = false,
    }) => {
      'budget_id': id,
      'space_id': space,
      'category_id': key == null ? null : category(space, key),
      'versions': <Map<String, Object?>>[
        {'valid_from': since, 'amount_cents': cents, 'rollover': rollover},
      ],
    };
    budgets.addAll([
      budget('budget-total', meSpace, null, 190000),
      budget('budget-groceries', meSpace, 'groceries', 36000, rollover: true),
      budget('budget-restaurants', meSpace, 'restaurants', 6000),
      budget('budget-leisure', meSpace, 'leisure', 12000),
      budget('budget-transport', meSpace, 'transport', 18000),
      budget('budget-home-groceries', homeSpace, 'groceries', 30000),
    ]);
    goals.addAll([
      {
        'goal_id': 'goal-monthly',
        'space_id': meSpace,
        'kind': 'monthly',
        'name': null,
        'target_cents': 25000,
        'due_on': null,
        'account_id': null,
        'saved_cents': null,
      },
      {
        'goal_id': 'goal-japan',
        'space_id': meSpace,
        'kind': 'project',
        'name': 'Voyage au Japon',
        'target_cents': 350000,
        'due_on': '2027-10-01',
        'account_id': null,
        'saved_cents': 124000,
      },
    ]);
  }

  void _provisions() {
    Row provision(
      String id,
      String space,
      String name,
      int cents,
      String key,
      DateTime due, {
      String? signature,
    }) => {
      'provision_id': id,
      'space_id': space,
      'name': name,
      'amount_cents': cents,
      'category_id': category(space, key),
      'due_dates': ['2000-${day(due).substring(5)}'],
      'signature': signature,
    };
    provisions.addAll([
      provision(
        'provision-car',
        meSpace,
        'Assurance auto',
        54000,
        'vehicle_insurance',
        DateTime(2027, 3, 15),
      ),
      provision(
        'provision-gifts',
        meSpace,
        'Cadeaux de Noël',
        30000,
        'gifts',
        DateTime(2026, 12, 23),
      ),
      provision(
        'provision-tax',
        homeSpace,
        'Taxe foncière',
        96000,
        'taxes',
        DateTime(2027, 10, 15),
      ),
    ]);
  }

  void _sharing() {
    visibilities.addAll([
      {'account_id': online, 'space_id': homeSpace, 'level': 'balance'},
      {'account_id': partnerAccount, 'space_id': homeSpace, 'level': 'balance'},
    ]);
    accountSources.add({'account_id': joint, 'owner_id': partner});
    contributionPlans.add({
      'space_id': homeSpace,
      'valid_from': day(DateTime(today.year, today.month - 3)),
      'mode': 'equal',
      'need_cents': 100000,
      'computed_cents': 49000,
      'currency': 'EUR',
      'due_day': 5,
      'shares': <String, Object?>{me: 50000, partner: 50000},
    });
    requests.addAll([
      {
        'id': 'request-budget',
        'space_id': homeSpace,
        'kind': 'budget',
        'payload': <String, Object?>{
          'category_id': category(homeSpace, 'home_maintenance'),
          'amount_cents': 8000,
          'currency': 'EUR',
          'rollover': false,
        },
        'previous': null,
        'status': 'pending',
        'created_by': partner,
        'decided_by': null,
        'created_at': _ago(days: 1, hour: 18, minute: 12),
        'space_request_votes': <Object?>[],
      },
      {
        'id': 'request-provision',
        'space_id': homeSpace,
        'kind': 'provision',
        'payload': <String, Object?>{
          'name': 'Taxe foncière',
          'amount_cents': 96000,
          'currency': 'EUR',
        },
        'previous': null,
        'status': 'applied',
        'created_by': me,
        'decided_by': partner,
        'created_at': '2026-11-20T08:00:00Z',
        'space_request_votes': <Object?>[
          <String, Object?>{'user_id': partner, 'accepted': true},
        ],
      },
    ]);
    // Two expenses paid by Camille for the home, one by Alex.
    final shared = [
      for (final row in transactions)
        if (row['account_id'] == checking &&
            '${row['raw_label']}'.contains('CARREFOUR MARKET'))
          row,
    ].reversed.take(2);
    for (final row in shared) {
      shareExpense(row, homeSpace, me);
    }
    final paidByAlex = {
      ...addTransaction(
        'alex-ikea',
        joint,
        today.subtract(const Duration(days: 4)),
        'CB IKEA LYON',
        -12990,
        'home_goods',
      ),
      'account_id': partnerAccount,
    };
    transactions
      ..removeLast()
      ..add(paidByAlex);
    shareExpense(paidByAlex, homeSpace, partner);
    settlements.add({
      'id': 'settlement-1',
      'space_id': homeSpace,
      'from_user': partner,
      'to_user': me,
      'amount_cents': 4200,
      'currency': 'EUR',
      'transaction_id': null,
      'created_at': '2026-11-30T19:00:00Z',
    });
    invitations.add({'token': invitationToken, 'space_id': homeSpace});
  }

  /// Marks [row] as an expense of [space] paid by [payer], whole or for
  /// [part] of it, divided into equal parts. What is shared leaves the
  /// personal space for the same category of [space].
  void shareExpense(Row row, String space, String payer, {int? part}) {
    final total = row['amount_cents']! as int;
    final cents = part ?? total;
    final own = splits.firstWhere(
      (split) => split['transaction_id'] == row['id'],
    );
    splits.removeWhere((split) => split['transaction_id'] == row['id']);
    if (cents != total) {
      addSplit(row, own['space_id'], own['category_id'], total - cents);
    }
    addSplit(row, space, matchingCategory(space, own['category_id']), cents);
    countSplits(row);
    row['manually_categorized'] = true;
    row['shared_space_id'] = space;
    row['paid_by'] = payer;
    row['version'] = (row['version']! as int) + 1;
    sharedExpenses.add({
      'transaction_id': row['id'],
      'space_id': space,
      'amount_cents': cents,
      'payer_id': payer,
      'balanced': true,
      'transactions': <String, Object?>{'currency': row['currency']},
      'shared_expense_shares': equalShares(cents),
    });
  }

  /// The time a phone showed [days] days before [today]: the same one
  /// wherever the tests run.
  String _ago({required int days, required int hour, int minute = 0}) =>
      DateTime(
        today.year,
        today.month,
        today.day - days,
        hour,
        minute,
        12,
        345,
        678,
      ).toUtc().toIso8601String();

  void _inbox() {
    Row last(String label) =>
        transactions.lastWhere((row) => row['raw_label'] == label);
    final restaurants = [
      for (final row in transactions)
        if (row['category_id'] == category(meSpace, 'restaurants') &&
            '${row['booked_at']}'.startsWith(day(today).substring(0, 7)))
          -(row['amount_cents']! as int),
    ];
    final rent = last('PRLV SEPA REGIE DU RHONE LOYER');
    final films = last('PRLV NETFLIX COM');
    final lastMonth = BudgetMonth(today.year, today.month).previous;
    void tell(
      String kind,
      String createdAt,
      Row payload, {
      String? space,
      bool read = false,
    }) => notifications.add({
      'id': 'notification-${notifications.length}',
      'space_id': space,
      'kind': kind,
      'payload': payload,
      'created_at': createdAt,
      'read_at': read ? _ago(days: 6, hour: 20) : null,
    });

    tell('consent_expiring', _ago(days: 0, hour: 8), {
      'connection_id': onlineBank,
      'institution_name': 'Néo Banque',
      'expires_at': connections.last['consent_expires_at'],
      'days_left': 5,
    });
    tell('change_request', '${requests.first['created_at']}', {
      'request_id': 'request-budget',
      'request_kind': 'budget',
      'author_name': 'Alex Martin',
    }, space: homeSpace);
    // A month that starts has nothing to tell yet.
    if (restaurants.isNotEmpty) {
      tell('budget_threshold', _ago(days: 2, hour: 5), {
        'budget_id': 'budget-restaurants',
        'category_id': category(meSpace, 'restaurants'),
        'percent': 100,
        'spent_cents': restaurants.reduce((sum, cents) => sum + cents),
        'budgeted_cents': 6000,
        'currency': 'EUR',
        'month': day(DateTime(today.year, today.month)),
      }, space: meSpace);
    }
    tell(
      'large_expense',
      _ago(days: 10, hour: 5),
      {
        'transaction_id': rent['id'],
        'account_id': rent['account_id'],
        'label': rent['counterparty'],
        'amount_cents': rent['amount_cents'],
        'currency': 'EUR',
        'booked_on': rent['booked_at'],
      },
      space: meSpace,
      read: true,
    );
    tell(
      'new_subscription',
      _ago(days: 28, hour: 5),
      {
        'transaction_id': films['id'],
        'label': films['raw_label'],
        'amount_cents': films['amount_cents'],
        'currency': 'EUR',
      },
      space: meSpace,
      read: true,
    );
    tell(
      'budget_threshold',
      _ago(days: 29, hour: 5),
      {
        'budget_id': 'budget-leisure',
        'category_id': category(meSpace, 'leisure'),
        'percent': 80,
        'spent_cents': 9820,
        'budgeted_cents': 12000,
        'currency': 'EUR',
        'month': day(lastMonth.key),
      },
      space: meSpace,
      read: true,
    );
    tell(
      'month_ended',
      _ago(days: today.day - 1, hour: 7),
      {
        'month': day(lastMonth.key),
        'currency': 'EUR',
        'income_cents': 245000,
        'spent_cents': 214730,
      },
      space: meSpace,
      read: true,
    );
  }

  /// [cents] in two equal parts, the odd cent for Camille.
  static List<Object?> equalShares(int cents) => <Object?>[
    <String, Object?>{'user_id': me, 'amount_cents': cents - cents ~/ 2},
    <String, Object?>{'user_id': partner, 'amount_cents': cents ~/ 2},
  ];
}
