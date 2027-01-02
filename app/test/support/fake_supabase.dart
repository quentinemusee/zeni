import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:yet_another_json_isolate/yet_another_json_isolate.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/usecases/split_need.dart';

import 'demo_household.dart';
import 'fake_postgrest.dart';

part 'fake_auth.dart';
part 'fake_contributions.dart';
part 'fake_imports.dart';
part 'fake_late_changes.dart';

/// Where the client keeps what proves that a link was asked for from here.
class _MemoryStorage extends GotrueAsyncStorage {
  final _items = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _items[key];

  @override
  Future<void> removeItem({required String key}) async => _items.remove(key);

  @override
  Future<void> setItem({required String key, required String value}) async =>
      _items[key] = value;
}

/// An account that signs in with a password.
class FakeEmailAccount {
  new({required this.password, this.name = 'Camille', this.isConfirmed = true});

  /// What signs in, if the owner of the address has chosen it.
  String? password;

  /// The name typed when the account was created.
  final String name;

  /// Whether the link of a mail was opened.
  bool isConfirmed;

  /// Does what a link of a mail does, on any device: the password given
  /// before the address was proven is forgotten (`on_auth_user_confirmed`).
  void confirm() {
    if (!isConfirmed) password = null;
    isConfirmed = true;
  }
}

/// A mail of the server, with the link and the code it carries.
class FakeMail {
  const new({
    required this.to,
    required this.kind,
    required this.link,
    required this.code,
  });

  final String to;

  /// `signup` or `recovery`.
  final String kind;

  /// Where the reader arrives once the server has checked the link of the
  /// mail: the page of the website that hands it to the app.
  final Uri link;

  /// The digits that open the same session, typed in the app by who reads
  /// the mail on any device.
  final String code;

  /// What Android gives the app when the link is opened on the phone.
  String get appLink => '${link.path}?${link.query}';
}

/// Decodes on the spot: a real isolate never answers under fake time.
class _InlineJson implements YAJsonIsolate {
  @override
  Future<dynamic> decode(String json) async => jsonDecode(json);

  @override
  Future<String> encode(Object? json) async => jsonEncode(json);

  @override
  Future<void> initialize() async {}

  @override
  Future<void> dispose() async {}

  @override
  String? get debugName => null;
}

class _FakeHttp extends http.BaseClient {
  new(this._server);

  final FakeSupabase _server;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().bytesToString();
    final response = await _server._answer(request, body);
    if (_server.lostAnswers.contains(request.url.pathSegments.last)) {
      throw http.ClientException('Connection lost', request.url);
    }
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

/// A function the server offers: the names of its parameters, and what it
/// does with them. `app_contract_test.dart` compares it with the real one.
class FakeFunction {
  const new(
    this.parameters,
    this.run, {
    this.optional = const {},
    this.returns,
  });

  /// Every parameter a call may have.
  final List<String> parameters;

  /// Those among [parameters] a call may leave out.
  final Set<String> optional;

  /// What it answers with: `rows`, or the JSON type of a value; null when
  /// the app does not read it.
  final String? returns;

  final Object? Function(Row p) run;
}

/// An in-memory Supabase project answering the HTTP calls the app makes.
///
/// Full-app tests run the real repositories, database, router and screens
/// against it: only the network, Google sign-in and the platform are
/// replaced. The calculations are simplified versions of the SQL ones (which
/// pgTAP tests cover); `app_contract_test.dart` checks that every function
/// and column used here exists in the real schema.
class FakeSupabase {
  new({DateTime? today}) : data = DemoHousehold(today: today ?? defaultToday);

  /// The day the tests run on.
  static final defaultToday = DateTime(2026, 12, 16);

  final DemoHousehold data;

  /// When true, every call fails as without a network.
  bool offline = false;

  /// How long each answer takes.
  Duration latency = Duration.zero;

  /// The names of the functions and tables called, in order.
  final List<String> calls = [];

  /// Errors thrown instead of answering, by function or table name.
  final Map<String, FakePostgrestError> failures = {};

  /// The functions whose work is done, but whose answer never comes.
  final Set<String> lostAnswers = {};

  /// The tables and functions of a later version of the server, that this one
  /// lacks.
  final Set<String> missing = {};

  /// What the app has to do without on the phones of the testers, who get it
  /// before the server is up to date.
  static const Set<String> sinceTheTesters = {
    'notifications',
    'notification_settings',
    'alert_thresholds',
    'space_alert_mutes',
    'mark_notifications_read',
    'register_device',
    'unregister_device',
    'reset_alert_thresholds',
    'set_alert_thresholds',
    'set_space_alerts',
    'contribution_plans',
    'contribution_need',
    'contribution_months',
    'contribution_transfers',
    'set_contribution',
    'propose_contributions',
    'stop_contributions',
    'account_imports',
    'preview_import',
    'import_lines',
    'undo_import',
    'offline_kinds',
    'sort_transaction_once',
    'split_transaction_once',
    'set_manual_balance_once',
    mainCurrency,
    'set_space_currency',
    'uncounted_spending',
    'settle_plan_payments',
    'v_converted_net_worth',
  };

  /// In [missing]: the spaces have no main currency yet, and a `select` that
  /// names one fails.
  static const mainCurrency = 'main_currency';

  /// Who the session of the phone belongs to.
  String user = DemoHousehold.me;

  /// The changes made without a connection it has taken, by user and id:
  /// their kind, and the word it answered.
  final Map<String, ({String kind, String word})> appliedChanges = {};

  /// The phones it sends the notifications to, with the language of each.
  final Map<String, String> phones = {};

  /// Whether the server still knows the session of the phone.
  bool knowsSession = true;

  /// How the session of the phone was opened: `google` or `email`.
  String provider = 'google';

  /// The address of the account the session belongs to.
  String email = 'camille@example.org';

  /// The accounts that sign in with a password, by address.
  final Map<String, FakeEmailAccount> emailAccounts = {};

  /// The mails the server has sent, the last one at the end.
  final List<FakeMail> mails = [];

  /// What the links of the mails stand for, until they are used.
  final Map<String, ({String email, String challenge})> _authCodes = {};

  /// The code of the last mail sent to each address, until it is used or its
  /// link is opened.
  final Map<String, ({String code, String kind})> _mailCodes = {};

  /// Does what opening the link of [mail] on another device does: the address
  /// is confirmed, no session opens on this phone, and the code of the mail
  /// is spent.
  void openElsewhere(FakeMail mail) {
    emailAccounts[mail.to]!.confirm();
    _mailCodes.remove(mail.to);
    _authCodes.removeWhere((_, asked) => asked.email == mail.to);
  }

  /// What a sync with any bank ends with: `ok`, `expired`, `rate_limited`
  /// or `failed`.
  String bankOutcome = 'ok';

  /// The bank being linked, between its consent and the return link.
  Row? _linking;

  /// The calls the server did not expect: a test must end without any. The
  /// app turns every error into a message, which would hide them.
  final List<String> surprises = [];

  /// What an import has to know to be undone.
  final Map<
    Object?,
    ({
      String? setBalanceAt,
      String countedUntil,
      Set<Object?> transactions,
      Object? balance,
      Object? expected,
      Object? balanceAt,
    })
  >
  _importDetails = {};

  int _nextId = 0;

  String _id(String prefix) => '$prefix-new-${_nextId++}';

  /// The client the app uses.
  late final SupabaseClient client = SupabaseClient(
    'http://zeni.test',
    'publishable-key',
    httpClient: _FakeHttp(this),
    isolate: _InlineJson(),
    authOptions: AuthClientOptions(
      autoRefreshToken: false,
      pkceAsyncStorage: _MemoryStorage(),
    ),
    postgrestOptions: const PostgrestClientOptions(retryEnabled: false),
  );

  Future<http.Response> _answer(http.BaseRequest request, String body) async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (offline) throw http.ClientException('No network', request.url);
    final [area, _, ...path] = request.url.pathSegments;
    final name = path.last;
    calls.add(name);
    if (missing.contains(name)) {
      final error = path.first == 'rpc'
          ? const FakePostgrestError('PGRST202', 'no such function')
          : const FakePostgrestError('PGRST205', 'no such table');
      return jsonResponse(error.toJson(), request: request, status: 404);
    }
    if (name == 'spaces' &&
        missing.contains(mainCurrency) &&
        '${request.url.queryParameters['select']}'.contains(mainCurrency)) {
      return jsonResponse(
        const FakePostgrestError(
          '42703',
          'column spaces.main_currency does not exist',
        ).toJson(),
        request: request,
        status: 400,
      );
    }
    try {
      if (failures[name] case final failure?) throw failure;
      final json =
          (body.isEmpty ? null : jsonDecode(body)) ?? const <String, Object?>{};
      if (area == 'auth') return _auth(name, request, json as Row);
      if (area == 'functions') {
        return jsonResponse(_edge(name, json as Row), request: request);
      }
      if (path.length == 2 && path.first == 'rpc') {
        final result = _call(name, json as Row);
        return result is _Nothing
            ? http.Response('', 204, request: request)
            : jsonResponse(result, request: request);
      }
      if (request.method == 'PATCH') {
        _patch(name, request.url.queryParameters, json as Row);
        return http.Response('', 204, request: request);
      }
      final rows = queryRows(tables[name] ?? _unknown(name), {
        ...request.url.queryParameters,
      });
      final single = '${request.headers['Accept']}'.contains('pgrst.object');
      if (!single) return jsonResponse(rows, request: request);
      if (rows.length != 1) {
        throw const FakePostgrestError('PGRST116', 'not one row', status: 406);
      }
      return jsonResponse(rows.single, request: request);
    } on Object catch (error) {
      if (error is! FakePostgrestError) {
        surprises.add('$name: $error');
        rethrow;
      }
      if (error.code.startsWith('PGRST') && error.code != 'PGRST116' ||
          error.code == '42703') {
        surprises.add('$name: ${error.message}');
      }
      return jsonResponse(
        switch (area) {
          'functions' => {'error': error.code},
          'auth' => {'error_code': error.code, 'msg': error.message},
          _ => error.toJson(),
        },
        request: request,
        status: error.status,
      );
    }
  }

  static Never _unknown(String name) =>
      throw FakePostgrestError('PGRST205', 'no table $name', status: 404);

  /// The tables and views the app reads, by name.
  late final Map<String, List<Row>> _fixed = {
    'profiles': data.profiles,
    'spaces': data.spaces,
    'accounts': data.accounts,
    'bank_connections': data.connections,
    'categories': data.categories,
    'v_transactions': data.transactions,
    'transaction_splits': data.splits,
    'categorization_rules': data.rules,
    'provision_matches': data.provisionMatches,
    'ignored_series': _ignoredSeries,
    'shared_expenses': data.sharedExpenses,
    'settlements': data.settlements,
    'contribution_plans': data.contributionPlans,
    'account_imports': data.imports,
    'space_requests': data.requests,
    'account_visibilities': data.visibilities,
    'account_sources': data.accountSources,
    'notifications': data.notifications,
    'notification_settings': data.notificationSettings,
    'alert_thresholds': data.alertThresholds,
    'space_alert_mutes': data.mutedSpaces,
  };

  Map<String, List<Row>> get tables => {
    ..._fixed,
    'v_net_worth': _netWorth(),
    'v_converted_net_worth': _convertedNetWorth(),
  };

  void _patch(String table, Map<String, String> filters, Row changes) {
    // Without a projection, these are the rows of the table themselves.
    for (final row in queryRows(tables[table] ?? _unknown(table), filters)) {
      for (final column in changes.keys) {
        if (!row.containsKey(column)) {
          throw FakePostgrestError('42703', 'column $column does not exist');
        }
      }
      row.addAll(changes);
    }
  }

  // -- Auth ----------------------------------------------------------------

  /// A session of Camille, as the phone keeps it.
  static String session({
    bool expired = false,
    String user = DemoHousehold.me,
    String email = 'camille@example.org',
    String provider = 'google',
  }) {
    String encode(Object value) =>
        base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    final end = DateTime.utc(expired ? 2020 : 2100);
    final claims = {'sub': user, 'exp': end.millisecondsSinceEpoch ~/ 1000};
    return jsonEncode({
      'access_token': '${encode({'alg': 'none'})}.${encode(claims)}.signature',
      'token_type': 'bearer',
      'refresh_token': 'refresh-token',
      'user': _userJson(user: user, email: email, provider: provider),
    });
  }

  static Row _userJson({
    required String user,
    required String email,
    required String provider,
  }) => {
    'id': user,
    'aud': 'authenticated',
    'email': email,
    'app_metadata': {
      'provider': provider,
      'providers': [provider],
    },
  };

  Object? get _session =>
      jsonDecode(session(user: user, email: email, provider: provider));

  http.Response _auth(String name, http.BaseRequest request, Row body) {
    switch ((name, request.url.queryParameters['grant_type'])) {
      case ('token', 'id_token'):
        knowsSession = true;
        provider = 'google';
        email = 'camille@example.org';
        if (data.profiles.isEmpty) data.welcomeCamille();
        return jsonResponse(_session, request: request);
      case ('token', 'refresh_token') when knowsSession:
        return jsonResponse(_session, request: request);
      case ('token', 'refresh_token'):
        return jsonResponse(
          {'error_code': 'refresh_token_not_found', 'msg': 'Not found'},
          request: request,
          status: 400,
        );
      case ('logout', _) when knowsSession:
        knowsSession = false;
        return http.Response('', 204, request: request);
      case ('logout', _):
        return jsonResponse(
          {'error_code': 'user_not_found', 'msg': 'Not found'},
          request: request,
          status: 403,
        );
      default:
        return jsonResponse(
          _emailAuth(name, request.url.queryParameters, body),
          request: request,
        );
    }
  }

  // -- Edge Functions ------------------------------------------------------

  Object? _edge(String name, Row body) {
    switch (name) {
      case 'bank-institutions':
        return {
          'institutions': [
            for (final bank in const [
              'Banque des Alpes',
              'Banque du Midi',
              'Caisse du Rhône',
              'Crédit Atlantique',
              'Néo Banque',
            ])
              {'name': bank, 'country': body['country'], 'logo_url': null},
          ],
        };
      case 'bank-link':
        _linking = body;
        return {'url': 'https://provider.test/consent'};
      case 'bank-complete':
        final request = _linking;
        if (request == null) {
          throw const FakePostgrestError('invalid_state', '', status: 403);
        }
        _linking = null;
        _link(request);
        return {'ok': true};
      case 'bank-sync':
        final only = body['connection_id'];
        return {
          'results': [
            for (final connection in data.connections)
              if (only == null || connection['id'] == only)
                {'outcome': bankOutcome},
          ],
        };
      case 'bank-unlink':
        final id = body['connection_id'];
        final gone = {
          for (final account in data.accounts)
            if (account['connection_id'] == id) account['id'],
        };
        data.connections.removeWhere((row) => row['id'] == id);
        data.accounts.removeWhere((row) => gone.contains(row['id']));
        data.transactions.removeWhere(
          (row) => gone.contains(row['account_id']),
        );
        _forget((row, payload) => payload['connection_id'] == id);
        _forget(
          (row, payload) =>
              payload['transaction_id'] != null &&
              data.transactions.every(
                (transaction) => transaction['id'] != payload['transaction_id'],
              ),
        );
        return {'ok': true};
      case 'delete-account':
        if (!knowsSession) {
          throw const FakePostgrestError('unauthorized', '', status: 401);
        }
        if (body['confirm'] != true) {
          throw const FakePostgrestError('invalid_request', '');
        }
        data.forgetCamille();
        emailAccounts.remove(email);
        knowsSession = false;
        return {'deleted': true};
      default:
        return _unknown(name);
    }
  }

  /// Links the bank of [request], or renews its link.
  void _link(Row request) {
    final expiresAt =
        '${DemoHousehold.day(data.today.add(const Duration(days: 180)))}'
        'T09:00:00Z';
    final renewed = request['connection_id'];
    if (renewed != null) {
      data.connections.firstWhere(
        (row) => row['id'] == renewed,
      )['consent_expires_at'] = expiresAt;
      _forget(
        (row, payload) =>
            row['read_at'] == null && payload['connection_id'] == renewed,
      );
      return;
    }
    final id = _id('connection');
    final syncedAt = '${DemoHousehold.day(data.today)}T10:00:00Z';
    data.connections.add({
      'id': id,
      'institution_name': request['name'],
      'institution_country': request['country'],
      'consent_expires_at': expiresAt,
      'status': 'active',
      'last_synced_at': syncedAt,
    });
    final account = _id('account');
    data
      ..accounts.add({
        'id': account,
        'owner_space_id': DemoHousehold.meSpace,
        'connection_id': id,
        'kind': 'checking',
        'name': 'Compte chèques',
        'institution_name': request['name'],
        'iban_masked': 'FR76 •••• 7788',
        'currency': 'EUR',
        'balance_cents': 32010,
        'balance_at': syncedAt,
        'expected_balance_cents': null,
        'is_card': false,
      })
      ..addTransaction(
        _id('transaction'),
        account,
        data.today,
        'CB CAFE DU MIDI',
        -420,
        'restaurants',
      );
  }

  // -- Functions -----------------------------------------------------------

  Object? _call(String name, Row p) {
    final function = functions[name];
    if (function == null) {
      throw FakePostgrestError('PGRST202', 'no function $name', status: 404);
    }
    final known = function.parameters.toSet();
    final wrong = {
      ...p.keys.toSet().difference(known),
      ...known.difference({...p.keys, ...function.optional}),
    };
    if (wrong.isNotEmpty) {
      throw FakePostgrestError(
        'PGRST202',
        'no function $name: check $wrong',
        status: 404,
      );
    }
    final result = function.run(p);
    _followAccounts();
    final type = result is _Nothing ? null : jsonTypeOf(result);
    if (type != (function.returns == 'rows' ? 'array' : function.returns)) {
      throw StateError('$name answers with $type');
    }
    return result;
  }

  late final Map<String, FakeFunction> functions = {
    'transaction_versions': FakeFunction(
      const [],
      returns: 'array',
      (p) => [
        for (final row in data.transactions) [row['id'], row['version']],
      ],
    ),
    'set_transaction_category': FakeFunction(
      const ['p_transaction_id', 'p_category_id', 'p_learn', 'p_apply_to_past'],
      returns: 'number',
      _setCategory,
    ),
    'split_transaction': FakeFunction(const [
      'p_transaction_id',
      'p_splits',
    ], _split),
    'create_category': FakeFunction(
      const ['p_space_id', 'p_parent_id', 'p_name', 'p_icon', 'p_color'],
      returns: 'string',
      (p) {
        final id = _id('category');
        data.categories.add({
          'id': id,
          'space_id': p['p_space_id'],
          'parent_id': p['p_parent_id'],
          'name_key': null,
          'name': p['p_name'],
          'icon': p['p_icon'],
          'color': p['p_color'],
          'system_kind': null,
          'position': 100 + _nextId,
          'hidden': false,
          'created_by': DemoHousehold.me,
        });
        return id;
      },
    ),
    'update_category': FakeFunction(
      const ['p_category_id', 'p_name', 'p_icon', 'p_color'],
      (p) {
        final category = _category(p['p_category_id']);
        // The subcategories that had the colour of their group follow it.
        for (final row in data.categories) {
          if (row['parent_id'] == category['id'] &&
              row['color'] == category['color']) {
            row['color'] = p['p_color'];
          }
        }
        category
          ..['name'] = p['p_name']
          ..['icon'] = p['p_icon']
          ..['color'] = p['p_color'];
        return const _Nothing();
      },
    ),
    'move_category': FakeFunction(const ['p_category_id', 'p_parent_id'], (p) {
      final category = _category(p['p_category_id']);
      if (p['p_parent_id'] != null &&
          data.categories.any((row) => row['parent_id'] == category['id'])) {
        throw const FakePostgrestError.forbidden();
      }
      category
        ..['parent_id'] = p['p_parent_id']
        ..['position'] = 100 + _nextId++;
      return const _Nothing();
    }),
    'set_category_hidden': FakeFunction(const ['p_category_id', 'p_hidden'], (
      p,
    ) {
      _category(p['p_category_id'])['hidden'] = p['p_hidden'];
      return const _Nothing();
    }),
    'reorder_categories': FakeFunction(
      const ['p_space_id', 'p_parent_id', 'p_category_ids'],
      (p) {
        final ids = p['p_category_ids']! as List;
        for (final (index, id) in ids.indexed) {
          _category(id)['position'] = index;
        }
        return const _Nothing();
      },
    ),
    'delete_category': FakeFunction(const ['p_category_id'], (p) {
      final category = _category(p['p_category_id']);
      if (category['name_key'] != null) {
        throw const FakePostgrestError.forbidden();
      }
      final space = category['space_id'];
      final gone = {
        for (final row in data.categories)
          if (row['id'] == category['id'] || row['parent_id'] == category['id'])
            row['id'],
      };
      data.categories.removeWhere((row) => gone.contains(row['id']));
      data.rules.removeWhere((row) => gone.contains(row['category_id']));
      for (final row in data.transactions) {
        if (!gone.contains(row['category_id'])) continue;
        final rule = data.rules
            .where((rule) => rule['pattern'] == row['normalized_label'])
            .firstOrNull;
        _sortInto(
          row,
          rule?['category_id'] ??
              DemoHousehold.category('$space', 'uncategorized'),
          manual: false,
        );
      }
      return const _Nothing();
    }),
    'create_categorization_rule': FakeFunction(
      const ['p_space_id', 'p_fragment', 'p_category_id'],
      (p) {
        data.rules.add({
          'id': _id('rule'),
          'space_id': p['p_space_id'],
          'match_kind': 'contains',
          'pattern': DemoHousehold.normalize('${p['p_fragment']}'),
          'category_id': p['p_category_id'],
          'hits': 0,
        });
        return const _Nothing();
      },
    ),
    'delete_categorization_rule': FakeFunction(const ['p_rule_id'], (p) {
      data.rules.removeWhere((row) => row['id'] == p['p_rule_id']);
      return const _Nothing();
    }),
    'create_manual_account': FakeFunction(
      const [
        'p_space_id',
        'p_name',
        'p_kind',
        'p_balance_cents',
        'p_currency',
        'p_institution_name',
      ],
      returns: 'string',
      (p) {
        final id = _id('account');
        data.accounts.add({
          'id': id,
          'owner_space_id': p['p_space_id'],
          'connection_id': null,
          'kind': p['p_kind'],
          'name': p['p_name'],
          'institution_name': p['p_institution_name'],
          'iban_masked': null,
          'currency': p['p_currency'],
          'balance_cents': p['p_balance_cents'],
          'balance_at': '${DemoHousehold.day(data.today)}T10:00:00Z',
          'expected_balance_cents': null,
          'is_card': false,
        });
        return id;
      },
    ),
    'update_manual_account': FakeFunction(
      const [
        'p_account_id',
        'p_name',
        'p_kind',
        'p_balance_cents',
        'p_institution_name',
      ],
      (p) {
        _account(p['p_account_id'])
          ..['name'] = p['p_name']
          ..['kind'] = p['p_kind']
          ..['balance_cents'] = p['p_balance_cents']
          ..['institution_name'] = p['p_institution_name'];
        return const _Nothing();
      },
    ),
    'delete_manual_account': FakeFunction(const ['p_account_id'], (p) {
      data.accounts.removeWhere((row) => row['id'] == p['p_account_id']);
      return const _Nothing();
    }),
    'set_account_kind': FakeFunction(const ['p_account_id', 'p_kind'], (p) {
      _account(p['p_account_id'])['kind'] = p['p_kind'];
      return const _Nothing();
    }),
    ..._budgetFunctions,
    ..._provisionFunctions,
    ..._sharingFunctions,
    ..._expenseFunctions,
    ..._contributionFunctions,
    ..._importFunctions,
    ..._lateChangeFunctions,
    ..._notificationFunctions,
  };

  Row _transaction(Object? id) => data.transactions.firstWhere(
    (row) => row['id'] == id,
    orElse: () => throw const FakePostgrestError.forbidden(),
  );

  Row _category(Object? id) => data.categories.firstWhere(
    (row) => row['id'] == id,
    orElse: () => throw const FakePostgrestError.forbidden(),
  );

  Row _account(Object? id) => data.accounts.firstWhere(
    (row) => row['id'] == id,
    orElse: () => throw const FakePostgrestError.forbidden(),
  );

  static void _touch(Row transaction) =>
      transaction['version'] = (transaction['version']! as int) + 1;

  /// Categorizes the personal part of [transaction]: what is shared stays
  /// in its space.
  void _sortInto(Row transaction, Object? categoryId, {required bool manual}) {
    final space = transaction['space_id'];
    final shared = data.sharedExpenses
        .where((row) => row['transaction_id'] == transaction['id'])
        .fold(0, (sum, row) => sum + _cents(row));
    final personal = _cents(transaction) - shared;
    if (personal == 0) {
      throw const FakePostgrestError.invalid('this expense is shared');
    }
    data
      ..splits.removeWhere(
        (row) =>
            row['transaction_id'] == transaction['id'] &&
            row['space_id'] == space,
      )
      ..addSplit(transaction, space, categoryId, personal)
      ..countSplits(transaction);
    transaction['manually_categorized'] = manual;
    _touch(transaction);
  }

  Object? _setCategory(Row p) {
    final transaction = _transaction(p['p_transaction_id']);
    final label = transaction['normalized_label'];
    _sortInto(transaction, p['p_category_id'], manual: true);
    if (p['p_learn'] == true) {
      data.rules
        ..removeWhere((row) => row['pattern'] == label)
        ..add({
          'id': _id('rule'),
          'space_id': transaction['space_id'],
          'match_kind': 'exact',
          'pattern': label,
          'category_id': p['p_category_id'],
          'hits': 1,
        });
    }
    if (p['p_apply_to_past'] != true) return 0;
    final others = [
      for (final row in data.transactions)
        if (row['id'] != transaction['id'] &&
            row['space_id'] == transaction['space_id'] &&
            row['normalized_label'] == label &&
            row['manually_categorized'] == false &&
            row['transfer_pair_id'] == null)
          row,
    ];
    for (final row in others) {
      _sortInto(row, p['p_category_id'], manual: false);
    }
    return others.length;
  }

  Object? _split(Row p) {
    final transaction = _transaction(p['p_transaction_id']);
    final parts = (p['p_splits']! as List).cast<Row>();
    final total = parts.fold(0, (sum, part) => sum + _cents(part));
    if (total != transaction['amount_cents']) {
      throw const FakePostgrestError.invalid('the parts do not add up');
    }
    data.splits.removeWhere(
      (row) => row['transaction_id'] == transaction['id'],
    );
    for (final part in parts) {
      data.addSplit(
        transaction,
        transaction['space_id'],
        part['category_id'],
        _cents(part),
      );
    }
    data.countSplits(transaction);
    transaction['manually_categorized'] = true;
    _touch(transaction);
    return const _Nothing();
  }

  static int _cents(Row row) => row['amount_cents']! as int;

  // -- Budgets -------------------------------------------------------------

  Row _space(Object? id) => data.spaces.firstWhere(
    (row) => row['id'] == id,
    orElse: () => throw const FakePostgrestError.forbidden(),
  );

  int _startDay(Object? space) =>
      _space(space)['budget_month_start_day']! as int;

  static BudgetMonth _month(Object? key) {
    final date = DateTime.parse('$key');
    return BudgetMonth(date.year, date.month);
  }

  static DateTime _firstDay(BudgetMonth month, int startDay) {
    final last = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, startDay < last ? startDay : last);
  }

  BudgetMonth _current(Object? space) =>
      BudgetMonth.containing(data.today, startDay: _startDay(space));

  /// The money movements of [space] in [month] with their flow, as
  /// `v_budget_flows` gives them.
  Iterable<
    ({String flow, String category, String? top, int cents, Object? currency})
  >
  _flows(Object? space, BudgetMonth month) sync* {
    final startDay = _startDay(space);
    final kinds = {
      for (final account in data.accounts) account['id']: account['kind'],
    };
    final byId = {for (final row in data.transactions) row['id']: row};
    final categoriesById = {for (final row in data.categories) row['id']: row};
    for (final split in data.splits) {
      final transaction = byId[split['transaction_id']];
      if (transaction == null ||
          split['space_id'] != space ||
          (transaction['shared_space_id'] != space &&
              kinds[transaction['account_id']] != 'checking')) {
        continue;
      }
      final day = DateTime.parse('${transaction['booked_at']}');
      if (BudgetMonth.containing(day, startDay: startDay) != month) continue;
      final category = categoriesById[split['category_id']]!;
      final cents = _cents(split);
      final pair = byId[transaction['transfer_pair_id']];
      final flow = switch (category['system_kind']) {
        'income' => 'income',
        'savings' => 'savings',
        'transfer' =>
          pair != null && kinds[pair['account_id']] != 'checking'
              ? 'savings'
              : 'transfer',
        'uncategorized' when cents > 0 => 'income',
        _ => 'expense',
      };
      yield (
        flow: flow,
        category: '${category['id']}',
        top: category['parent_id'] as String?,
        cents: cents,
        currency: transaction['currency'],
      );
    }
  }

  int _spent(Object? space, Object? category, BudgetMonth month) {
    var cents = 0;
    final currency = _currency(space);
    for (final flow in _flows(space, month)) {
      if (flow.flow != 'expense' || flow.currency != currency) continue;
      if (category == null ||
          flow.category == category ||
          flow.top == category) {
        cents -= flow.cents;
      }
    }
    return cents;
  }

  // -- Currencies -----------------------------------------------------------

  /// The main currency of [space]: the one of what it plans.
  String _currency(Object? space) => '${_space(space)['main_currency']}';

  /// The currency most current accounts of [space] use, EUR without any: the
  /// present one when it is among those with as many accounts.
  String _majority(Object? space) {
    final counts = <String, int>{};
    for (final account in data.accounts) {
      if (account['owner_space_id'] == space &&
          account['kind'] == 'checking' &&
          account['currency'] != null) {
        counts.update(
          '${account['currency']}',
          (n) => n + 1,
          ifAbsent: () => 1,
        );
      }
    }
    if (counts.isEmpty) return 'EUR';
    final most = counts.values.reduce((a, b) => a > b ? a : b);
    if (counts[_currency(space)] == most) return _currency(space);
    return (counts.keys.where((code) => counts[code] == most).toList()..sort())
        .first;
  }

  /// Whether [space] planned something in its main currency.
  bool _plans(Object? space) =>
      data.goals.any(
        (row) => row['space_id'] == space && row['kind'] == 'monthly',
      ) ||
      [
        data.budgets,
        data.provisions,
        data.contributionPlans,
      ].any((rows) => rows.any((row) => row['space_id'] == space));

  /// A space nobody chose a currency for follows its current accounts, until
  /// it plans something.
  void _followAccounts() {
    for (final space in data.spaces) {
      if (space['main_currency_chosen'] != true && !_plans(space['id'])) {
        space['main_currency'] = _majority(space['id']);
      }
    }
  }

  /// What [space] plans follows, amounts untouched: its projects keep their
  /// currency, and its contributions change from the next month.
  void _setCurrency(Object? space, Object? currency, {required bool chosen}) {
    for (final goal in data.goals) {
      if (goal['space_id'] == space) goal['currency'] ??= _currency(space);
    }
    _space(space)
      ..['main_currency'] = currency ?? _majority(space)
      ..['main_currency_chosen'] = chosen;
    final current = _current(space);
    final inForce = _planAt(space, current);
    final later = [
      for (final plan in data.contributionPlans)
        if (plan['space_id'] == space &&
            _month(plan['valid_from']).compareTo(current) > 0)
          plan,
    ];
    for (final plan in later) {
      if (plan['currency'] != null) plan['currency'] = _currency(space);
    }
    if (later.isEmpty &&
        inForce != null &&
        inForce['currency'] != _currency(space)) {
      data.contributionPlans.add({
        ...inForce,
        'valid_from': DemoHousehold.day(current.next.key),
        'currency': _currency(space),
      });
    }
  }

  /// What came in, went out and was saved in [space] in [month], in
  /// [currency].
  Row _summary(Object? space, BudgetMonth month, [Object? currency]) {
    currency ??= _currency(space);
    final totals = {'income': 0, 'expense': 0, 'savings': 0, 'transfer': 0};
    for (final flow in _flows(space, month)) {
      if (flow.currency != currency) continue;
      totals.update(flow.flow, (sum) => sum + flow.cents);
    }
    return {
      'currency': currency,
      'income_cents': totals['income'],
      'spent_cents': -totals['expense']!,
      'saved_cents': -totals['savings']!,
    };
  }

  List<Row> _summaries(Object? space, BudgetMonth month) => _byCurrency(
    (currency) => _summary(space, month, currency),
    data.accounts.where(
      (account) =>
          account['owner_space_id'] == space && account['kind'] == 'checking',
    ),
    main: _currency(space),
    hasMore: _provisionsOf(space).isNotEmpty || _flows(space, month).isNotEmpty,
    others: {for (final flow in _flows(space, month)) flow.currency},
  );

  /// The lines of a total of [accounts], one for each of their currencies and
  /// of the [others], by code: that of the [main] one only when something is
  /// counted in it ([hasMore]) or an account has it, and an empty one for the
  /// accounts whose bank has not told theirs yet.
  static List<Row> _byCurrency(
    Row Function(String currency) line,
    Iterable<Row> accounts, {
    required String main,
    required bool hasMore,
    Iterable<Object?> others = const [],
  }) {
    final held = {for (final account in accounts) account['currency']};
    final currencies = {
      for (final currency in [...held, ...others, if (hasMore) main])
        if (currency != null) '$currency',
    }.toList()..sort();
    return [
      for (final currency in currencies) line(currency),
      if (held.contains(null))
        {for (final column in line(main).keys) column: 0, 'currency': null},
    ];
  }

  static List<Row> _versions(Row budget) => budget['versions']! as List<Row>;

  /// What [budget] is worth in [month], `null` before it and once it ended.
  Row? _version(Row budget, BudgetMonth month) {
    final version = _versions(budget)
        .where((row) => _month(row['valid_from']).compareTo(month) <= 0)
        .lastOrNull;
    return version?['amount_cents'] == null ? null : version;
  }

  Row? _progress(Row budget, BudgetMonth month) {
    final version = _version(budget, month);
    if (version == null) return null;
    final (space, category) = (budget['space_id'], budget['category_id']);
    var carried = 0;
    for (
      var m = _month(_versions(budget).first['valid_from']);
      m.compareTo(month) < 0;
      m = m.next
    ) {
      final past = _version(budget, m);
      carried = past?['rollover'] == true
          ? carried + _cents(past!) - _spent(space, category, m)
          : 0;
    }
    return {
      'budget_id': budget['budget_id'],
      'category_id': category,
      'currency': _currency(space),
      'amount_cents': version['amount_cents'],
      'rollover': version['rollover'],
      'carried_cents': carried,
      'available_cents': _cents(version) + carried,
      'spent_cents': _spent(space, category, month),
    };
  }

  /// The limit of [category] in [space] this month, in cents.
  int? limitOf(String space, String? category) {
    final budget = _budget(space, category);
    final version = budget == null ? null : _version(budget, _current(space));
    return version == null ? null : _cents(version);
  }

  Row? _budget(Object? space, Object? category) => data.budgets
      .where(
        (row) => row['space_id'] == space && row['category_id'] == category,
      )
      .firstOrNull;

  Row _goal(Row goal, BudgetMonth month) {
    final target = goal['target_cents']! as int;
    if (goal['kind'] == 'monthly') {
      return {
        'goal_id': goal['goal_id'],
        'kind': 'monthly',
        'name': null,
        'currency': _currency(goal['space_id']),
        'target_cents': target,
        'due_on': null,
        'account_id': null,
        'saved_cents': _summary(goal['space_id'], month)['saved_cents'],
        'months_left': null,
        'monthly_effort_cents': null,
      };
    }
    final account = goal['account_id'];
    final saved = account == null
        ? goal['saved_cents']! as int
        : _account(account)['balance_cents']! as int;
    final due = _month(goal['due_on']);
    final left = ((due.year - month.year) * 12 + due.month - month.month + 1)
        .clamp(0, 1200);
    final missing = target > saved ? target - saved : 0;
    return {
      'goal_id': goal['goal_id'],
      'kind': 'project',
      'name': goal['name'],
      // A project keeps its currency, or that of the account it follows.
      'currency': account == null
          ? goal['currency'] ?? _currency(goal['space_id'])
          : _account(account)['currency'],
      'target_cents': target,
      'due_on': goal['due_on'],
      'account_id': account,
      'saved_cents': saved,
      'months_left': left,
      'monthly_effort_cents': (missing / (left == 0 ? 1 : left)).ceil(),
    };
  }

  /// Whether [space] has another member who must agree with a change.
  bool _needsAgreement(Object? space) => data.members.any(
    (member) =>
        member['space_id'] == space &&
        member['user_id'] != DemoHousehold.me &&
        member['trust_all'] != true,
  );

  /// Applies [change] to [space], or asks the other members first.
  Object? _changeShared(
    Object? space,
    String kind,
    Row payload,
    void Function() change,
  ) {
    if (_needsAgreement(space)) {
      data.requests.add({
        'id': _id('request'),
        'space_id': space,
        'kind': kind,
        'payload': payload,
        'previous': null,
        'status': 'pending',
        'created_by': DemoHousehold.me,
        'decided_by': null,
        'created_at': '${DemoHousehold.day(data.today)}T10:00:00Z',
        'space_request_votes': <Object?>[],
      });
    } else {
      change();
    }
    return const _Nothing();
  }

  void _setBudget(Row p) {
    final (space, category) = (p['p_space_id'], p['p_category_id']);
    var budget = _budget(space, category);
    if (budget == null) {
      data.budgets.add(
        budget = {
          'budget_id': _id('budget'),
          'space_id': space,
          'category_id': category,
          'versions': <Row>[],
        },
      );
    }
    _changeFromNow(budget, {
      'amount_cents': p['p_amount_cents'],
      'rollover': p['p_rollover'],
    });
  }

  /// Ends [budget]: the past months keep it, unless it has none.
  void _deleteBudget(Row? budget) {
    if (budget == null) return;
    _changeFromNow(budget, {'amount_cents': null, 'rollover': false});
    if (_versions(budget).length > 1) return;
    final id = budget['budget_id'];
    data.budgets.remove(budget);
    data.alertThresholds.removeWhere((row) => row['budget_id'] == id);
    _forget((row, payload) => payload['budget_id'] == id);
  }

  void _changeFromNow(Row budget, Row version) {
    final current = _current(budget['space_id']);
    _versions(budget)
      ..removeWhere((row) => _month(row['valid_from']).compareTo(current) >= 0)
      ..add({'valid_from': DemoHousehold.day(current.key), ...version});
  }

  static const _spaceMonth = ['p_space_id', 'p_month'];

  late final Map<String, FakeFunction> _budgetFunctions = {
    'budget_month_bounds': FakeFunction(_spaceMonth, returns: 'rows', (p) {
      final month = _month(p['p_month']);
      final startDay = _startDay(p['p_space_id']);
      final next = _firstDay(month.next, startDay);
      return [
        {
          'starts_on': DemoHousehold.day(_firstDay(month, startDay)),
          'ends_on': DemoHousehold.day(
            DateTime(next.year, next.month, next.day - 1),
          ),
        },
      ];
    }),
    'month_summary': FakeFunction(_spaceMonth, returns: 'rows', (p) {
      return _summaries(p['p_space_id'], _month(p['p_month']));
    }),
    'month_summaries': FakeFunction(
      const ['p_space_id', 'p_until', 'p_months'],
      returns: 'rows',
      (p) {
        final until = _month(p['p_until']);
        final count = (p['p_months']! as int).clamp(1, 36);
        return [
          for (var back = count - 1; back >= 0; back--)
            for (final key in [DateTime(until.year, until.month - back)])
              for (final row in _summaries(
                p['p_space_id'],
                BudgetMonth(key.year, key.month),
              ))
                {'month': DemoHousehold.day(key), ...row},
        ];
      },
    ),
    'uncounted_spending': FakeFunction(_spaceMonth, returns: 'rows', (p) {
      final space = p['p_space_id'];
      final main = _currency(space);
      final spent = <String, int>{};
      for (final flow in _flows(space, _month(p['p_month']))) {
        if (flow.flow != 'expense' || flow.currency == main) continue;
        spent.update(
          '${flow.currency}',
          (sum) => sum - flow.cents,
          ifAbsent: () => -flow.cents,
        );
      }
      return [
        for (final currency in spent.keys.toList()..sort())
          if (spent[currency] != 0)
            {'currency': currency, 'spent_cents': spent[currency]},
      ];
    }),
    'set_space_currency': FakeFunction(const ['p_space_id', 'p_currency'], (p) {
      final space = p['p_space_id'];
      // Not one of the caller: refused.
      _space(space);
      final currency = p['p_currency'];
      if (currency != null && !RegExp(r'^[A-Z]{3}$').hasMatch('$currency')) {
        throw const FakePostgrestError.invalid('not a currency');
      }
      final chosen = currency != null;
      void change() => _setCurrency(space, currency, chosen: chosen);
      if (_space(space)['kind'] != 'shared') {
        change();
        return const _Nothing();
      }
      return _changeShared(space, 'main_currency', {
        'currency': currency ?? _majority(space),
        'chosen': chosen,
      }, change);
    }),
    'budget_progress': FakeFunction(
      _spaceMonth,
      returns: 'rows',
      (p) => [
        for (final budget in data.budgets)
          if (budget['space_id'] == p['p_space_id'])
            ?_progress(budget, _month(p['p_month'])),
      ],
    ),
    'savings_goal_progress': FakeFunction(
      _spaceMonth,
      returns: 'rows',
      (p) => [
        for (final goal in data.goals)
          if (goal['space_id'] == p['p_space_id'])
            _goal(goal, _month(p['p_month'])),
      ],
    ),
    'set_budget': FakeFunction(
      const ['p_space_id', 'p_category_id', 'p_amount_cents', 'p_rollover'],
      (p) => _changeShared(p['p_space_id'], 'budget', {
        'category_id': p['p_category_id'],
        'amount_cents': p['p_amount_cents'],
        'rollover': p['p_rollover'],
        'currency': _currency(p['p_space_id']),
      }, () => _setBudget(p)),
    ),
    'delete_budget': FakeFunction(const ['p_budget_id'], (p) {
      final budget = data.budgets.firstWhere(
        (row) => row['budget_id'] == p['p_budget_id'],
      );
      return _changeShared(budget['space_id'], 'budget', {
        'category_id': budget['category_id'],
        'deleted': true,
      }, () => _deleteBudget(budget));
    }),
    'set_monthly_savings_goal': FakeFunction(
      const ['p_space_id', 'p_target_cents'],
      (p) {
        data.goals
          ..removeWhere(
            (row) =>
                row['kind'] == 'monthly' && row['space_id'] == p['p_space_id'],
          )
          ..add({
            'goal_id': _id('goal'),
            'space_id': p['p_space_id'],
            'kind': 'monthly',
            'target_cents': p['p_target_cents'],
          });
        return const _Nothing();
      },
    ),
    'create_project': FakeFunction(
      const [
        'p_space_id',
        'p_name',
        'p_target_cents',
        'p_due_on',
        'p_account_id',
        'p_saved_cents',
      ],
      (p) {
        data.goals.add({
          'goal_id': _id('goal'),
          'space_id': p['p_space_id'],
          'kind': 'project',
          'name': p['p_name'],
          'target_cents': p['p_target_cents'],
          'due_on': p['p_due_on'],
          'account_id': p['p_account_id'],
          'saved_cents': p['p_saved_cents'],
        });
        return const _Nothing();
      },
    ),
    'update_project': FakeFunction(
      const [
        'p_project_id',
        'p_name',
        'p_target_cents',
        'p_due_on',
        'p_account_id',
        'p_saved_cents',
      ],
      (p) {
        data.goals.firstWhere((row) => row['goal_id'] == p['p_project_id'])
          ..['name'] = p['p_name']
          ..['target_cents'] = p['p_target_cents']
          ..['due_on'] = p['p_due_on']
          ..['account_id'] = p['p_account_id']
          ..['saved_cents'] = p['p_saved_cents'];
        return const _Nothing();
      },
    ),
    'delete_savings_goal': FakeFunction(const ['p_goal_id'], (p) {
      data.goals.removeWhere((row) => row['goal_id'] == p['p_goal_id']);
      return const _Nothing();
    }),
    'set_budget_month_start_day': FakeFunction(const ['p_space_id', 'p_day'], (
      p,
    ) {
      _space(p['p_space_id'])['budget_month_start_day'] = p['p_day'];
      return const _Nothing();
    }),
  };

  // -- Provisions ----------------------------------------------------------

  /// The next due date of [provision] from [month] on.
  static DateTime _nextDue(Row provision, BudgetMonth month) {
    final candidates = [
      for (final due in provision['due_dates']! as List)
        for (final year in [month.year, month.year + 1])
          DateTime(
            year,
            int.parse('$due'.substring(5, 7)),
            int.parse('$due'.substring(8, 10)),
          ),
    ]..sort();
    return candidates.firstWhere((date) => !date.isBefore(month.key));
  }

  Row _provision(Row provision, BudgetMonth month) {
    final amount = _cents(provision);
    final perYear = (provision['due_dates']! as List).length;
    final cycle = 12 ~/ perYear;
    final next = _nextDue(provision, month);
    final left = (next.year - month.year) * 12 + next.month - month.month + 1;
    final share = (amount / cycle).ceil();
    final reserved = (amount - share * (left - 1)).clamp(0, amount);
    final match = data.provisionMatches
        .where((row) => row['provision_id'] == provision['provision_id'])
        .firstOrNull;
    final paid = match == null ? null : _transaction(match['transaction_id']);
    return {
      'provision_id': provision['provision_id'],
      'name': provision['name'],
      'currency': _currency(provision['space_id']),
      'amount_cents': amount,
      'category_id': provision['category_id'],
      'signature': provision['signature'],
      'due_dates': provision['due_dates'],
      'share_cents': share,
      'reserved_cents': paid == null ? reserved : 0,
      'next_due_on': DemoHousehold.day(next),
      'next_months_left': left,
      'next_reserved_cents': reserved,
      'last_due_on': paid?['booked_at'],
      'last_transaction_id': paid?['id'],
      'last_paid_cents': paid == null ? null : -_cents(paid),
      'last_shortfall_cents': paid == null ? null : 0,
    };
  }

  /// The series a member dismissed.
  List<Row> get _ignoredSeries => data.ignoredSeries;

  List<Row> _recurring(Object? space) {
    final current = _current(space);
    final startDay = _startDay(space);
    final past = [
      current.previous.previous.previous,
      current.previous.previous,
      current.previous,
    ];
    final checking = {
      for (final account in data.accounts)
        if (account['kind'] == 'checking') account['id'],
    };
    final groups = <String, Map<BudgetMonth, List<Row>>>{};
    for (final row in data.transactions) {
      if (row['space_id'] != space ||
          row['transfer_pair_id'] != null ||
          !checking.contains(row['account_id'])) {
        continue;
      }
      final month = BudgetMonth.containing(
        DateTime.parse('${row['booked_at']}'),
        startDay: startDay,
      );
      final key = '${row['counterparty'] ?? row['normalized_label']}';
      ((groups[key] ??= {})[month] ??= []).add(row);
    }
    final series = <Row>[];
    for (final MapEntry(:key, value: byMonth) in groups.entries) {
      if (past.any((month) => byMonth[month]?.length != 1)) continue;
      if (_ignoredSeries.any(
        (s) => s['space_id'] == space && s['signature'] == key,
      )) {
        continue;
      }
      final last = byMonth[past.last]!.single;
      final booked = DateTime.parse('${last['booked_at']}');
      final next = DateTime(booked.year, booked.month + 1, booked.day);
      series.add({
        'signature': key,
        'account_id': last['account_id'],
        'currency': last['currency'],
        'amount_cents': last['amount_cents'],
        'last_booked_on': last['booked_at'],
        'next_due_on': DemoHousehold.day(next),
        'expected':
            !byMonth.containsKey(current) &&
            next.isBefore(_firstDay(current.next, startDay)),
      });
    }
    return series..sort((a, b) => _cents(b).abs().compareTo(_cents(a).abs()));
  }

  Iterable<Row> _provisionsOf(Object? space) =>
      data.provisions.where((row) => row['space_id'] == space);

  /// What is available in [space]; null when it has no current account and
  /// nothing to pay.
  List<Row> _header(Object? space) {
    final combined = _space(space)['combined_view'] == true;
    final shown = {
      for (final row in data.visibilities)
        if (row['space_id'] == space) row['account_id'],
    };
    final accounts = data.accounts.where(
      (account) =>
          account['kind'] == 'checking' &&
          (account['owner_space_id'] == space ||
              combined && shown.contains(account['id'])),
    );
    final main = _currency(space);
    final planned = _recurring(space).where((row) => row['expected'] == true);
    Row line(String currency) {
      var balance = 0;
      for (final account in accounts) {
        if (account['currency'] != currency) continue;
        balance +=
            (account['expected_balance_cents'] ?? account['balance_cents'])!
                as int;
      }
      var reserved = 0;
      // What a space plans is in its main currency.
      for (final provision in _provisionsOf(space)) {
        if (currency != main) break;
        reserved +=
            _provision(provision, _current(space))['reserved_cents']! as int;
      }
      var out = 0;
      var into = 0;
      for (final series in planned) {
        if (series['currency'] != currency) continue;
        final cents = _cents(series);
        if (cents < 0) out -= cents;
        if (cents > 0) into += cents;
      }
      return {
        'currency': currency,
        'balance_cents': balance,
        'reserved_cents': reserved,
        'planned_out_cents': out,
        'planned_in_cents': into,
        'available_cents': balance - reserved - out,
        'month_end_cents': balance - out + into,
      };
    }

    return _byCurrency(
      line,
      accounts,
      main: main,
      hasMore: planned.isNotEmpty || _provisionsOf(space).isNotEmpty,
      others: {for (final series in planned) series['currency']},
    );
  }

  static const _provisionFields = [
    'p_name',
    'p_amount_cents',
    'p_category_id',
    'p_due_dates',
    'p_source_transaction_id',
  ];

  Row _provisionRow(Object? id, Object? space, Row p) => {
    'provision_id': id,
    'space_id': space,
    'name': p['p_name'],
    'amount_cents': p['p_amount_cents'],
    'category_id': p['p_category_id'],
    'due_dates': p['p_due_dates'],
    'signature': p['p_source_transaction_id'] == null
        ? null
        : _transaction(p['p_source_transaction_id'])['normalized_label'],
  };

  late final Map<String, FakeFunction> _provisionFunctions = {
    'provision_progress': FakeFunction(
      _spaceMonth,
      returns: 'rows',
      (p) => [
        for (final provision in data.provisions)
          if (provision['space_id'] == p['p_space_id'])
            _provision(provision, _month(p['p_month'])),
      ],
    ),
    'recurring_series': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) => _recurring(p['p_space_id']),
    ),
    'balance_header': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) => _header(p['p_space_id']),
    ),
    'create_provision': FakeFunction(
      const ['p_space_id', ..._provisionFields],
      returns: 'string',
      (p) {
        final id = _id('provision');
        data.provisions.add(_provisionRow(id, p['p_space_id'], p));
        return id;
      },
    ),
    'update_provision': FakeFunction(
      const ['p_provision_id', ..._provisionFields],
      (p) {
        final index = data.provisions.indexWhere(
          (row) => row['provision_id'] == p['p_provision_id'],
        );
        data.provisions[index] = _provisionRow(
          p['p_provision_id'],
          data.provisions[index]['space_id'],
          p,
        );
        return const _Nothing();
      },
    ),
    for (final ignored in const [true, false])
      (ignored
          ? 'ignore_recurring_series'
          : 'restore_recurring_series'): FakeFunction(
        const ['p_space_id', 'p_signature', 'p_amount_cents', 'p_currency'],
        (p) {
          final direction = (p['p_amount_cents']! as int).sign;
          _ignoredSeries.removeWhere(
            (row) =>
                row['space_id'] == p['p_space_id'] &&
                row['signature'] == p['p_signature'] &&
                row['direction'] == direction &&
                row['currency'] == p['p_currency'],
          );
          if (ignored) {
            _ignoredSeries.add({
              'space_id': p['p_space_id'],
              'signature': p['p_signature'],
              'direction': direction,
              'currency': p['p_currency'],
              'created_at': '${DemoHousehold.day(data.today)}T10:00:00Z',
            });
          }
          return const _Nothing();
        },
      ),
    'delete_provision': FakeFunction(const ['p_provision_id'], (p) {
      data.provisions.removeWhere(
        (row) => row['provision_id'] == p['p_provision_id'],
      );
      return const _Nothing();
    }),
    'link_provision': FakeFunction(
      const ['p_transaction_id', 'p_provision_id'],
      (p) {
        data.provisionMatches
          ..removeWhere((row) => row['transaction_id'] == p['p_transaction_id'])
          ..add({
            'transaction_id': p['p_transaction_id'],
            'provision_id': p['p_provision_id'],
            'kind': 'manual',
          });
        return const _Nothing();
      },
    ),
    'unlink_provision': FakeFunction(const ['p_transaction_id'], (p) {
      data.provisionMatches.removeWhere(
        (row) => row['transaction_id'] == p['p_transaction_id'],
      );
      return const _Nothing();
    }),
  };

  // -- Net worth -----------------------------------------------------------

  /// What each space of the user holds: its own accounts, and those its
  /// members show in it.
  List<Row> _netWorth() {
    final spaces = {for (final space in data.spaces) space['id']};
    final lines = <(Object?, Object?, Object?), Row>{};
    void add(Object? space, Row account) {
      if (account['is_card'] == true || !spaces.contains(space)) return;
      if (account['currency'] == null) return;
      final line = lines[(space, account['kind'], account['currency'])] ??= {
        'space_id': space,
        'kind': account['kind'],
        'currency': account['currency'],
        'balance_cents': 0,
        'account_count': 0,
        'expected_balance_cents': 0,
      };
      final balance = account['balance_cents']! as int;
      final expected = account['expected_balance_cents'] as int? ?? balance;
      line
        ..['balance_cents'] = (line['balance_cents']! as int) + balance
        ..['account_count'] = (line['account_count']! as int) + 1
        ..['expected_balance_cents'] =
            (line['expected_balance_cents']! as int) + expected;
    }

    for (final account in data.accounts) {
      add(account['owner_space_id'], account);
      for (final shown in data.visibilities) {
        if (shown['account_id'] == account['id']) {
          add(shown['space_id'], account);
        }
      }
    }
    return lines.values.toList();
  }

  /// The same in the main currency of the space, when it holds another one
  /// that has a rate.
  List<Row> _convertedNetWorth() {
    final rates = data.exchangeRates;
    final worth = _netWorth();
    return [
      for (final space in data.spaces)
        if (rates[space['main_currency']] case final main?)
          if (worth.where((line) => line['space_id'] == space['id']).toList()
              case final lines
              when lines.any(
                (line) =>
                    line['currency'] != space['main_currency'] &&
                    rates.containsKey(line['currency']),
              ))
            {
              'space_id': space['id'],
              'currency': space['main_currency'],
              'total_cents': lines
                  .map(
                    (line) => switch (rates[line['currency']]) {
                      final rate? =>
                        (line['expected_balance_cents']! as int) / rate * main,
                      null => 0,
                    },
                  )
                  .fold<double>(0, (sum, part) => sum + part)
                  .round(),
              'rates_on': DemoHousehold.day(
                data.today.subtract(const Duration(days: 1)),
              ),
              'left_out': {
                for (final line in lines)
                  if (!rates.containsKey(line['currency'])) line['currency'],
              }.toList(),
            },
    ];
  }

  // -- Sharing -------------------------------------------------------------

  void _decide(Row request, String status, {String? by}) {
    request
      ..['status'] = status
      ..['decided_by'] = by;
    // Nobody waits for an answer any more.
    _forget(
      (row, payload) =>
          row['read_at'] == null && payload['request_id'] == request['id'],
    );
    if (status != 'applied') return;
    final payload = request['payload']! as Row;
    final space = request['space_id'];
    switch (request['kind']) {
      case 'budget' when payload['deleted'] == true:
        _deleteBudget(_budget(space, payload['category_id']));
      case 'budget':
        _setBudget({
          'p_space_id': space,
          'p_category_id': payload['category_id'],
          'p_amount_cents': payload['amount_cents'],
          'p_rollover': payload['rollover'],
        });
      case 'expense_mode':
        _space(space)['shared_expense_mode'] = payload['mode'];
      case 'expense_split':
        _space(space)['expense_split'] = payload['split'];
      case 'combined_view':
        _space(space)['combined_view'] = true;
      case 'account_merge':
        data.accounts.removeWhere((row) => row['id'] == payload['account_id']);
      case 'main_currency':
        _setCurrency(
          space,
          payload['currency'],
          chosen: payload['chosen'] == true,
        );
      case 'contribution_plan':
        _setPlan(space, payload);
    }
  }

  /// Alex answers the last thing Camille asked for, on another phone.
  void answerAsAlex({required bool accept}) {
    final request = data.requests.lastWhere(
      (row) =>
          row['status'] == 'pending' && row['created_by'] == DemoHousehold.me,
    );
    (request['space_request_votes']! as List).add(<String, Object?>{
      'user_id': DemoHousehold.partner,
      'accepted': accept,
    });
    _decide(
      request,
      accept ? 'applied' : 'rejected',
      by: DemoHousehold.partner,
    );
  }

  /// A request that is still [status]: nobody decides twice.
  Row _request(Object? id, {String status = 'pending'}) =>
      data.requests.firstWhere(
        (row) => row['id'] == id && row['status'] == status,
        orElse: () => throw const FakePostgrestError.forbidden(),
      );

  late final Map<String, FakeFunction> _sharingFunctions = {
    'space_member_profiles': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) => [
        for (final member in data.members)
          if (member['space_id'] == p['p_space_id'])
            {
              ...member,
              'monthly_income_cents': member['user_id'] == DemoHousehold.me
                  ? data.profiles.single['monthly_income_cents']
                  : member['monthly_income_cents'],
            }..remove('space_id'),
      ],
    ),
    'invitation_preview': FakeFunction(const ['p_token'], returns: 'rows', (p) {
      final invitation = data.invitations
          .where((row) => row['token'] == p['p_token'])
          .firstOrNull;
      if (invitation == null) {
        throw const FakePostgrestError('P0002', 'no such invitation');
      }
      final space = invitation['space_id'];
      return [
        {
          'space_id': space,
          'space_name': invitation['name'] ?? _space(space)['name'],
          'member_count': 2,
          'is_member': data.members.any(
            (row) =>
                row['space_id'] == space && row['user_id'] == DemoHousehold.me,
          ),
          'invited_by': 'Alex Martin',
        },
      ];
    }),
    'create_shared_space': FakeFunction(const ['p_name'], returns: 'string', (
      p,
    ) {
      final id = _id('space');
      data.spaces.add({
        'id': id,
        'kind': 'shared',
        'name': p['p_name'],
        'budget_month_start_day': 1,
        'main_currency': 'EUR',
        'main_currency_chosen': false,
        'combined_view': false,
        'shared_expense_mode': 'common_balanced',
        'expense_split': null,
      });
      _join(id, role: 'owner');
      return id;
    }),
    'rename_space': FakeFunction(const ['p_space_id', 'p_name'], (p) {
      _space(p['p_space_id'])['name'] = p['p_name'];
      return const _Nothing();
    }),
    'create_space_invitation': FakeFunction(
      const ['p_space_id'],
      returns: 'string',
      (p) => DemoHousehold.invitationToken,
    ),
    'accept_space_invitation': FakeFunction(
      const ['p_token'],
      returns: 'string',
      (p) {
        final invitation = data.invitations.firstWhere(
          (row) => row['token'] == p['p_token'],
        );
        final space = '${invitation['space_id']}';
        if (data.spaces.every((row) => row['id'] != space)) {
          data.spaces.add({
            'id': space,
            'kind': 'shared',
            'name': invitation['name'],
            'budget_month_start_day': 1,
            'main_currency': 'EUR',
            'main_currency_chosen': false,
            'combined_view': false,
            'shared_expense_mode': 'common_balanced',
            'expense_split': null,
          });
        }
        _join(space);
        return space;
      },
    ),
    'leave_space': FakeFunction(const ['p_space_id'], (p) {
      final id = p['p_space_id'];
      data.spaces.removeWhere((row) => row['id'] == id);
      data.members.removeWhere((row) => row['space_id'] == id);
      data.accounts.removeWhere((row) => row['owner_space_id'] == id);
      data.mutedSpaces.removeWhere((row) => row['space_id'] == id);
      _forget((row, payload) => row['space_id'] == id);
      return const _Nothing();
    }),
    'set_account_visibility': FakeFunction(
      const ['p_account_id', 'p_space_id', 'p_level'],
      (p) {
        data.visibilities.removeWhere(
          (row) =>
              row['account_id'] == p['p_account_id'] &&
              row['space_id'] == p['p_space_id'],
        );
        if (p['p_level'] != null) {
          data.visibilities.add({
            'account_id': p['p_account_id'],
            'space_id': p['p_space_id'],
            'level': p['p_level'],
          });
        }
        return const _Nothing();
      },
    ),
    'move_account': FakeFunction(const ['p_account_id', 'p_space_id'], (p) {
      _account(p['p_account_id'])['owner_space_id'] = p['p_space_id'];
      return const _Nothing();
    }),
    'share_account': FakeFunction(
      const ['p_account_id', 'p_space_id'],
      returns: 'string',
      (p) {
        final account = _account(p['p_account_id']);
        // A common account is not shared a second time.
        if (account['owner_space_id'] != DemoHousehold.meSpace) {
          throw const FakePostgrestError.forbidden();
        }
        account['owner_space_id'] = p['p_space_id'];
        return p['p_account_id'];
      },
    ),
    'merge_common_account': FakeFunction(const ['p_account_id', 'p_into'], (p) {
      final account = _account(p['p_account_id']);
      final into = _account(p['p_into']);
      return _changeShared(account['owner_space_id'], 'account_merge', {
        'account_id': account['id'],
        'account_name': account['name'],
        'into_id': into['id'],
        'into_name': into['name'],
      }, () => data.accounts.remove(account));
    }),
    'unshare_account': FakeFunction(const ['p_account_id'], (p) {
      _account(p['p_account_id'])['owner_space_id'] = DemoHousehold.meSpace;
      return const _Nothing();
    }),
    'set_trust_all': FakeFunction(const ['p_space_id', 'p_trust'], (p) {
      data.members.firstWhere(
        (row) =>
            row['space_id'] == p['p_space_id'] &&
            row['user_id'] == DemoHousehold.me,
      )['trust_all'] = p['p_trust'];
      return const _Nothing();
    }),
    'set_combined_view': FakeFunction(const ['p_space_id', 'p_enabled'], (p) {
      if (p['p_enabled'] == true) {
        return _changeShared(p['p_space_id'], 'combined_view', {
          'enabled': true,
        }, () => _space(p['p_space_id'])['combined_view'] = true);
      }
      _space(p['p_space_id'])['combined_view'] = false;
      return const _Nothing();
    }),
    'set_shared_expense_mode': FakeFunction(
      const ['p_space_id', 'p_mode'],
      (p) => _changeShared(p['p_space_id'], 'expense_mode', {
        'mode': p['p_mode'],
      }, () => _space(p['p_space_id'])['shared_expense_mode'] = p['p_mode']),
    ),
    'set_expense_split': FakeFunction(
      const ['p_space_id', 'p_split'],
      (p) => _changeShared(p['p_space_id'], 'expense_split', {
        'split': p['p_split'],
      }, () => _space(p['p_space_id'])['expense_split'] = p['p_split']),
    ),
    'respond_to_request': FakeFunction(const ['p_request_id', 'p_accept'], (p) {
      final accept = p['p_accept']! as bool;
      final request = _request(p['p_request_id']);
      (request['space_request_votes']! as List).add(<String, Object?>{
        'user_id': DemoHousehold.me,
        'accepted': accept,
      });
      _decide(request, accept ? 'applied' : 'rejected', by: DemoHousehold.me);
      return const _Nothing();
    }),
    'cancel_request': FakeFunction(const ['p_request_id'], (p) {
      _decide(_request(p['p_request_id']), 'cancelled', by: DemoHousehold.me);
      return const _Nothing();
    }),
    'revert_request': FakeFunction(const ['p_request_id'], (p) {
      final request = _request(p['p_request_id'], status: 'applied');
      _decide(request, 'reverted', by: DemoHousehold.me);
      return const _Nothing();
    }),
  };

  void _join(String space, {String role = 'member'}) => data.members.add({
    'space_id': space,
    'user_id': DemoHousehold.me,
    'display_name': 'Camille Moreau',
    'avatar_url': null,
    'role': role,
    'trust_all': false,
    'joined_at': '${DemoHousehold.day(data.today)}T10:00:00Z',
  });

  // -- Shared expenses -----------------------------------------------------

  /// What each member of [space] is owed (positive) or owes.
  Map<String, int> _nets(Object? space) {
    final nets = {
      for (final member in data.members)
        if (member['space_id'] == space) '${member['user_id']}': 0,
    };
    void add(Object? user, int cents) =>
        nets.update('$user', (sum) => sum + cents, ifAbsent: () => cents);
    for (final expense in data.sharedExpenses) {
      if (expense['space_id'] != space || expense['balanced'] != true) continue;
      // The amounts have the sign of the transaction: an expense is
      // negative.
      add(expense['payer_id'], -_cents(expense));
      for (final share in expense['shared_expense_shares']! as List) {
        add((share as Row)['user_id'], _cents(share));
      }
    }
    for (final settlement in data.settlements) {
      if (settlement['space_id'] != space) continue;
      add(settlement['from_user'], _cents(settlement));
      add(settlement['to_user'], -_cents(settlement));
    }
    return nets;
  }

  Row _expense(Object? transactionId) => data.sharedExpenses.firstWhere(
    (row) => row['transaction_id'] == transactionId,
    orElse: () => throw const FakePostgrestError.forbidden(),
  );

  /// The parts sent by the app; equal ones when it sends none.
  static List<Object?> _shares(Object? shares, int cents) => shares is List
      ? [
          for (final share in shares) <String, Object?>{...(share as Row)},
        ]
      : DemoHousehold.equalShares(cents);

  late final Map<String, FakeFunction> _expenseFunctions = {
    'space_balance': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) => [
        for (final MapEntry(:key, :value) in _nets(p['p_space_id']).entries)
          {'currency': 'EUR', 'user_id': key, 'net_cents': value},
      ],
    ),
    'space_settle_plan': FakeFunction(const ['p_space_id'], returns: 'rows', (
      p,
    ) {
      final nets = _nets(p['p_space_id']);
      final debtor = nets.entries.where((net) => net.value < 0).firstOrNull;
      final creditor = nets.entries.where((net) => net.value > 0).firstOrNull;
      return [
        if (debtor != null && creditor != null)
          {
            'currency': 'EUR',
            'from_user': debtor.key,
            'to_user': creditor.key,
            'amount_cents': -debtor.value,
          },
      ];
    }),
    'settle_plan_payments': FakeFunction(
      const ['p_space_id'],
      returns: 'rows',
      (p) {
        final plan = _expenseFunctions['space_settle_plan']!.run(p)!;
        return [
          if (data.debtPaidOn case final day?)
            for (final debt in (plan as List<Object?>).cast<Row>())
              {
                'currency': debt['currency'],
                'from_user': debt['from_user'],
                'to_user': debt['to_user'],
                'booked_on': day,
              },
        ];
      },
    ),
    'share_expense': FakeFunction(
      const ['p_transaction_id', 'p_space_id', 'p_amount_cents', 'p_shares'],
      (p) {
        final transaction = _transaction(p['p_transaction_id']);
        data.shareExpense(
          transaction,
          '${p['p_space_id']}',
          DemoHousehold.me,
          part: p['p_amount_cents'] as int?,
        );
        final expense = _expense(transaction['id']);
        expense['shared_expense_shares'] = _shares(
          p['p_shares'],
          _cents(expense),
        );
        return const _Nothing();
      },
    ),
    'set_shared_expense_shares': FakeFunction(
      const ['p_transaction_id', 'p_shares'],
      (p) {
        final expense = _expense(p['p_transaction_id']);
        expense['shared_expense_shares'] = _shares(
          p['p_shares'],
          _cents(expense),
        );
        return const _Nothing();
      },
    ),
    'set_shared_expense_category': FakeFunction(
      const ['p_transaction_id', 'p_category_id'],
      (p) {
        final expense = _expense(p['p_transaction_id']);
        final transaction = _transaction(p['p_transaction_id']);
        for (final split in data.splits) {
          if (split['transaction_id'] == transaction['id'] &&
              split['space_id'] == expense['space_id']) {
            split['category_id'] = p['p_category_id'];
          }
        }
        data.countSplits(transaction);
        _touch(transaction);
        return const _Nothing();
      },
    ),
    'unshare_expense': FakeFunction(const ['p_transaction_id'], (p) {
      final expense = _expense(p['p_transaction_id']);
      final transaction = _transaction(p['p_transaction_id']);
      final space = '${transaction['space_id']}';
      final shared = data.splits.firstWhere(
        (split) =>
            split['transaction_id'] == transaction['id'] &&
            split['space_id'] == expense['space_id'],
      );
      data
        ..sharedExpenses.remove(expense)
        ..splits.removeWhere(
          (split) => split['transaction_id'] == transaction['id'],
        )
        ..addSplit(
          transaction,
          space,
          data.matchingCategory(space, shared['category_id']),
          _cents(transaction),
        )
        ..countSplits(transaction);
      transaction
        ..['shared_space_id'] = null
        ..['paid_by'] = null
        ..['manually_categorized'] = false;
      _touch(transaction);
      return const _Nothing();
    }),
    'record_settlement': FakeFunction(
      const ['p_space_id', 'p_from', 'p_to', 'p_amount_cents', 'p_currency'],
      (p) {
        data.settlements.add({
          'id': _id('settlement'),
          'space_id': p['p_space_id'],
          'from_user': p['p_from'],
          'to_user': p['p_to'],
          'amount_cents': p['p_amount_cents'],
          'currency': p['p_currency'],
          'transaction_id': null,
          'created_by': user,
          'created_at': '${DemoHousehold.day(data.today)}T10:00:00Z',
        });
        return const _Nothing();
      },
    ),
    'delete_settlement': FakeFunction(const ['p_settlement_id'], (p) {
      data.settlements.removeWhere((row) => row['id'] == p['p_settlement_id']);
      return const _Nothing();
    }),
  };

  // -- Notifications -------------------------------------------------------

  /// Removes the notifications that match [test].
  void _forget(bool Function(Row row, Row payload) test) => data.notifications
      .removeWhere((row) => test(row, row['payload']! as Row));

  late final Map<String, FakeFunction> _notificationFunctions = {
    'register_device': FakeFunction(const ['p_token', 'p_locale'], (p) {
      if (!const {'fr', 'en'}.contains(p['p_locale'])) {
        throw const FakePostgrestError.invalid('no such language');
      }
      phones['${p['p_token']}'] = '${p['p_locale']}';
      return const _Nothing();
    }),
    'unregister_device': FakeFunction(const ['p_token'], (p) {
      phones.remove(p['p_token']);
      return const _Nothing();
    }),
    'mark_notifications_read': FakeFunction(const ['p_until'], (p) {
      final until = DateTime.parse('${p['p_until']}');
      for (final row in data.notifications) {
        if (DateTime.parse('${row['created_at']}').isAfter(until)) continue;
        row['read_at'] ??= '${DemoHousehold.day(data.today)}T10:00:00Z';
      }
      return const _Nothing();
    }),
    'set_alert_thresholds': FakeFunction(const ['p_budget_id', 'p_percents'], (
      p,
    ) {
      final id = p['p_budget_id'];
      if (id != null && data.budgets.every((row) => row['budget_id'] != id)) {
        throw const FakePostgrestError.forbidden();
      }
      final percents = {...(p['p_percents']! as List).cast<int>()}.toList()
        ..sort();
      if (percents.length > 10 ||
          percents.any((percent) => percent < 1 || percent > 999)) {
        throw const FakePostgrestError.invalid('thresholds are from 1 to 999');
      }
      data.alertThresholds
        ..removeWhere((row) => row['budget_id'] == id)
        ..add({
          'user_id': DemoHousehold.me,
          'budget_id': id,
          'percents': percents,
        });
      return const _Nothing();
    }),
    'reset_alert_thresholds': FakeFunction(const ['p_budget_id'], (p) {
      final id = p['p_budget_id'];
      if (id == null) {
        throw const FakePostgrestError.invalid('the template follows nothing');
      }
      data.alertThresholds.removeWhere((row) => row['budget_id'] == id);
      return const _Nothing();
    }),
    'set_space_alerts': FakeFunction(const ['p_space_id', 'p_enabled'], (p) {
      final id = p['p_space_id'];
      if (data.spaces.every((row) => row['id'] != id)) {
        throw const FakePostgrestError.forbidden();
      }
      data.mutedSpaces.removeWhere((row) => row['space_id'] == id);
      if (p['p_enabled'] == false) {
        data.mutedSpaces.add({'user_id': DemoHousehold.me, 'space_id': id});
      }
      return const _Nothing();
    }),
  };
}

/// The result of a function returning `void`.
class _Nothing {
  const new();
}
