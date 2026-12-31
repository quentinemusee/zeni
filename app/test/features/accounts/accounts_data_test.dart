import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/data/accounts_dtos.dart';
import 'package:zeni/features/accounts/data/accounts_remote_data_source.dart';
import 'package:zeni/features/accounts/data/bank_functions_data_source.dart';
import 'package:zeni/features/accounts/data/drift_accounts_repository.dart';
import 'package:zeni/features/accounts/data/supabase_bank_link_repository.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/domain/entities/bank_sync_outcome.dart';
import 'package:zeni/features/accounts/domain/entities/institution.dart';
import 'package:zeni/features/accounts/domain/entities/net_worth.dart';

class MockAccountsRemote extends Mock implements AccountsRemoteDataSource;

class MockBankFunctions extends Mock implements BankFunctionsDataSource;

void main() {
  setUpAll(() => registerFallbackValue(AccountKind.checking));

  group('DriftAccountsRepository', () {
    late AppDatabase database;
    late MockAccountsRemote remote;
    late DriftAccountsRepository repository;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      remote = MockAccountsRemote();
      repository = DriftAccountsRepository(database, remote);
    });
    tearDown(() => database.close());

    void stubFetch({
      List<Map<String, Object?>> accounts = const [],
      List<Map<String, Object?>> connections = const [],
      List<Map<String, Object?>> netWorth = const [],
      List<Map<String, Object?>> converted = const [],
    }) {
      when(remote.fetchAccounts)
          .thenAnswer((_) async => accounts.map(AccountDto.fromJson).toList());
      when(remote.fetchConnections).thenAnswer(
        (_) async => connections.map(BankConnectionDto.fromJson).toList(),
      );
      when(remote.fetchNetWorth)
          .thenAnswer((_) async => netWorth.map(NetWorthDto.fromJson).toList());
      when(remote.fetchConvertedNetWorth).thenAnswer(
        (_) async => converted.map(ConvertedNetWorthDto.fromJson).toList(),
      );
    }

    test('caches what the server returns and streams it', () async {
      stubFetch(
        accounts: [
          {
            'id': 'a1',
            'owner_space_id': 's1',
            'connection_id': 'c1',
            'kind': 'checking',
            'name': 'Compte de dépôt',
            'institution_name': 'BNP Paribas',
            'iban_masked': 'FR76 •••• 0189',
            'currency': 'EUR',
            'balance_cents': 123456,
            'balance_at': '2026-12-12T04:00:00Z',
          },
          {
            'id': 'k1',
            'owner_space_id': 's1',
            'connection_id': 'c1',
            'kind': 'checking',
            'name': 'Visa',
            'currency': 'EUR',
            'balance_cents': -4200,
            'is_card': true,
          },
        ],
        connections: [
          {
            'id': 'c1',
            'institution_name': 'BNP Paribas',
            'institution_country': 'FR',
            'consent_expires_at': '2027-06-10T00:00:00Z',
            'status': 'active',
            'last_synced_at': null,
          },
        ],
        netWorth: [
          {
            'space_id': 's1',
            'kind': 'checking',
            'currency': 'EUR',
            'balance_cents': 123456,
            'account_count': 1,
          },
        ],
        converted: [
          {
            'space_id': 's1',
            'currency': 'EUR',
            'total_cents': 200000,
            'rates_on': '2026-12-30',
            'left_out': ['ARS', 'RUB'],
          },
        ],
      );

      expect((await repository.refresh()).isOk, isTrue);
      expect(await repository.watchAccounts().first, [
        Account(
          id: 'a1',
          spaceId: 's1',
          connectionId: 'c1',
          kind: AccountKind.checking,
          name: 'Compte de dépôt',
          institutionName: 'BNP Paribas',
          ibanMasked: 'FR76 •••• 0189',
          balance: const Money.eur(123456),
          balanceAt: DateTime.utc(2026, 12, 12, 4),
        ),
        const Account(
          id: 'k1',
          spaceId: 's1',
          connectionId: 'c1',
          kind: AccountKind.checking,
          name: 'Visa',
          balance: Money.eur(-4200),
          isCard: true,
        ),
      ]);
      expect(await repository.watchConnections().first, [
        BankConnection(
          id: 'c1',
          institutionName: 'BNP Paribas',
          institutionCountry: 'FR',
          consentExpiresAt: DateTime.utc(2027, 6, 10),
          status: BankConnectionStatus.active,
        ),
      ]);
      expect(
        await repository.watchNetWorth('s1').first,
        isA<NetWorth>().having((n) => n.lines, 'lines', const [
          NetWorthLine(
            kind: AccountKind.checking,
            balance: Money.eur(123456),
            accountCount: 1,
          ),
        ]),
      );

      final converted = (await repository.watchNetWorth('s1').first).converted!;
      expect(converted.total, const Money.eur(200000));
      expect(converted.ratesOn, DateTime(2026, 12, 30));
      expect(converted.leftOut.map((currency) => currency.code), [
        'ARS',
        'RUB',
      ]);
      expect((await repository.watchNetWorth('s2').first).converted, isNull);

      // A removed account disappears from the cache.
      stubFetch();
      expect((await repository.refresh()).isOk, isTrue);
      expect(await repository.watchAccounts().first, isEmpty);
      expect(await repository.watchConnections().first, isEmpty);
      expect((await repository.watchNetWorth('s1').first).isEmpty, isTrue);
    });

    test('turns server errors into failures', () async {
      when(
        remote.fetchAccounts,
      ).thenThrow(const PostgrestException(message: 'denied', code: '42501'));
      when(remote.fetchConnections).thenAnswer((_) async => []);
      when(remote.fetchNetWorth).thenAnswer((_) async => []);
      when(remote.fetchConvertedNetWorth).thenAnswer((_) async => []);
      expect(
        (await repository.refresh()).failureOrNull,
        isA<UnauthorizedFailure>(),
      );
    });

    test('writes manual accounts through the remote', () async {
      when(
        () => remote.createManualAccount(
          spaceId: 's1',
          name: 'PEA',
          kind: AccountKind.investment,
          balanceCents: 100,
          currency: 'EUR',
          institutionName: 'Fortuneo',
        ),
      ).thenAnswer((_) async => 'a2');
      when(
        () => remote.updateManualAccount(
          accountId: 'a2',
          name: 'PEA',
          kind: AccountKind.investment,
          balanceCents: 200,
        ),
      ).thenAnswer((_) async {});
      when(() => remote.deleteManualAccount('a2')).thenAnswer((_) async {});
      when(() => remote.setAccountKind('a2', AccountKind.savings))
          .thenAnswer((_) async {});

      expect(
        (await repository.createManualAccount(
          spaceId: 's1',
          name: 'PEA',
          kind: AccountKind.investment,
          balance: const Money.eur(100),
          institutionName: 'Fortuneo',
        )).valueOrNull,
        'a2',
      );
      expect(
        (await repository.updateManualAccount(
          accountId: 'a2',
          name: 'PEA',
          kind: AccountKind.investment,
          balance: const Money.eur(200),
        )).isOk,
        isTrue,
      );
      expect((await repository.deleteManualAccount('a2')).isOk, isTrue);
      expect(
        (await repository.setAccountKind('a2', AccountKind.savings)).isOk,
        isTrue,
      );
    });
  });

  group('SupabaseBankLinkRepository', () {
    late MockBankFunctions functions;
    late SupabaseBankLinkRepository repository;
    const bank = Institution(name: 'BNP Paribas', country: 'FR');

    setUp(() {
      functions = MockBankFunctions();
      repository = SupabaseBankLinkRepository(functions);
    });

    test('maps the function results', () async {
      when(() => functions.listInstitutions('FR')).thenAnswer(
        (_) async => [
          InstitutionDto.fromJson(const {
            'name': 'BNP Paribas',
            'country': 'FR',
            'logo_url': null,
          }),
        ],
      );
      when(
        () => functions.startLink(
          name: 'BNP Paribas',
          country: 'FR',
          connectionId: 'c1',
        ),
      ).thenAnswer((_) async => 'https://bank.example/consent');
      when(() => functions.completeLink(code: 'code', state: 'state'))
          .thenAnswer((_) async {});
      when(functions.sync).thenAnswer(
        (_) async => ['ok', 'expired', 'rate_limited', 'failed', 'new'],
      );
      when(() => functions.unlink('c1')).thenAnswer((_) async {});

      expect((await repository.listInstitutions('FR')).valueOrNull, [bank]);
      expect(
        (await repository.startLink(bank, connectionId: 'c1')).valueOrNull,
        Uri.parse('https://bank.example/consent'),
      );
      expect(
        (await repository.completeLink(code: 'code', state: 'state')).isOk,
        isTrue,
      );
      expect((await repository.sync()).valueOrNull, [
        BankSyncOutcome.ok,
        BankSyncOutcome.expired,
        BankSyncOutcome.rateLimited,
        BankSyncOutcome.failed,
        BankSyncOutcome.failed,
      ]);
      expect((await repository.unlink('c1')).isOk, isTrue);
    });

    test('maps function errors to failures', () async {
      Future<Failure?> failureFor(Object error) async {
        when(() => functions.unlink('c1')).thenThrow(error);
        return (await repository.unlink('c1')).failureOrNull;
      }

      FunctionException http(String code, [int status = 400]) =>
          FunctionsHttpException(status: status, details: {'error': code});

      expect(
        await failureFor(http('rate_limited', 429)),
        isA<BankRateLimitedFailure>(),
      );
      expect(
        await failureFor(http('unavailable', 502)),
        isA<BankUnavailableFailure>(),
      );
      expect(
        await failureFor(http('session_expired', 409)),
        isA<BankConsentFailure>(),
      );
      expect(
        await failureFor(http('consent_rejected', 403)),
        isA<BankConsentFailure>(),
      );
      expect(
        await failureFor(http('invalid_state', 403)),
        isA<BankConsentFailure>(),
      );
      expect(
        await failureFor(http('bank_not_configured', 503)),
        isA<BankNotConfiguredFailure>(),
      );
      expect(
        await failureFor(http('unauthorized', 401)),
        isA<UnauthorizedFailure>(),
      );
      expect(await failureFor(http('not_found', 404)), isA<NotFoundFailure>());
      expect(await failureFor(http('other', 500)), isA<UnexpectedFailure>());
      expect(
        await failureFor(
          const FunctionsHttpException(status: 500, details: 'text'),
        ),
        isA<UnexpectedFailure>(),
      );
      expect(
        await failureFor(const FunctionsFetchException(details: 'offline')),
        isA<NetworkFailure>(),
      );
      expect(await failureFor(StateError('x')), isA<UnexpectedFailure>());
    });
  });
}
