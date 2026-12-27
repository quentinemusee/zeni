import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/domain/entities/bank_sync_outcome.dart';
import 'package:zeni/features/accounts/domain/usecases/complete_bank_link.dart';
import 'package:zeni/features/accounts/domain/usecases/save_manual_account.dart';
import 'package:zeni/features/accounts/domain/usecases/sync_banks.dart';
import 'package:zeni/features/accounts/domain/usecases/unlink_bank.dart';

import '../../../helpers/fakes.dart';

void main() {
  late MockAccountsRepository accounts;
  late MockBankLinkRepository bankLink;

  setUpAll(registerFallbacks);

  setUp(() {
    accounts = MockAccountsRepository();
    bankLink = MockBankLinkRepository();
    when(accounts.refresh).thenAnswer((_) async => const Ok(null));
  });

  group('CompleteBankLink', () {
    test('rejects a return without code or with an error', () async {
      final complete = CompleteBankLink(bankLink, accounts);
      for (final result in [
        await complete(code: 'c', state: 's', error: 'access_denied'),
        await complete(state: 's'),
        await complete(code: '', state: 's'),
        await complete(code: 'c'),
        await complete(code: 'c', state: ''),
      ]) {
        expect(result, const Err<void, Failure>(BankConsentFailure()));
      }
      verifyNever(
        () => bankLink.completeLink(
          code: any(named: 'code'),
          state: any(named: 'state'),
        ),
      );
    });

    test('completes then refreshes', () async {
      when(() => bankLink.completeLink(code: 'c', state: 's'))
          .thenAnswer((_) async => const Ok(null));
      final result = await CompleteBankLink(bankLink, accounts)(
        code: 'c',
        state: 's',
      );
      expect(result.isOk, isTrue);
      verify(accounts.refresh).called(1);
    });

    test('stops on a failed completion', () async {
      when(() => bankLink.completeLink(code: 'c', state: 's'))
          .thenAnswer((_) async => const Err(BankConsentFailure()));
      final result = await CompleteBankLink(bankLink, accounts)(
        code: 'c',
        state: 's',
      );
      expect(result.failureOrNull, isA<BankConsentFailure>());
      verifyNever(accounts.refresh);
    });
  });

  group('SyncBanks', () {
    Future<Result<void, Failure>> run(
      Result<List<BankSyncOutcome>, Failure> synced,
    ) {
      when(bankLink.sync).thenAnswer((_) async => synced);
      return SyncBanks(bankLink, accounts)();
    }

    test('refreshes after a sync', () async {
      expect(
        (await run(const Ok([BankSyncOutcome.ok, BankSyncOutcome.expired])))
            .isOk,
        isTrue,
      );
      verify(accounts.refresh).called(1);
    });

    test('reports limits and outages, after refreshing', () async {
      expect(
        (await run(const Ok([BankSyncOutcome.ok, BankSyncOutcome.rateLimited])))
            .failureOrNull,
        isA<BankRateLimitedFailure>(),
      );
      expect(
        (await run(const Ok([BankSyncOutcome.failed]))).failureOrNull,
        isA<BankUnavailableFailure>(),
      );
      expect(
        (await run(const Err(NetworkFailure()))).failureOrNull,
        isA<NetworkFailure>(),
      );
      verify(accounts.refresh).called(3);
    });

    test('reports a failed refresh', () async {
      when(accounts.refresh)
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect((await run(const Ok([]))).failureOrNull, isA<NetworkFailure>());
    });
  });

  group('UnlinkBank', () {
    test('unlinks then refreshes', () async {
      when(() => bankLink.unlink('c1')).thenAnswer((_) async => const Ok(null));
      expect((await UnlinkBank(bankLink, accounts)('c1')).isOk, isTrue);
      verify(accounts.refresh).called(1);
    });

    test('stops on failure', () async {
      when(() => bankLink.unlink('c1'))
          .thenAnswer((_) async => const Err(NotFoundFailure()));
      expect(
        (await UnlinkBank(bankLink, accounts)('c1')).failureOrNull,
        isA<NotFoundFailure>(),
      );
      verifyNever(accounts.refresh);
    });
  });

  group('SaveManualAccount', () {
    test('creates with trimmed values, then refreshes', () async {
      when(
        () => accounts.createManualAccount(
          spaceId: any(named: 'spaceId'),
          name: any(named: 'name'),
          kind: any(named: 'kind'),
          balance: any(named: 'balance'),
          institutionName: any(named: 'institutionName'),
        ),
      ).thenAnswer((_) async => const Ok('a1'));
      final result = await SaveManualAccount(accounts)(
        spaceId: 's1',
        name: '  PEA ',
        kind: AccountKind.investment,
        balance: const Money.eur(100),
        institutionName: ' Fortuneo ',
      );
      expect(result.valueOrNull, 'a1');
      verify(
        () => accounts.createManualAccount(
          spaceId: 's1',
          name: 'PEA',
          kind: AccountKind.investment,
          balance: const Money.eur(100),
          institutionName: 'Fortuneo',
        ),
      ).called(1);
      verify(accounts.refresh).called(1);
    });

    test('updates an existing account', () async {
      when(
        () => accounts.updateManualAccount(
          accountId: any(named: 'accountId'),
          name: any(named: 'name'),
          kind: any(named: 'kind'),
          balance: any(named: 'balance'),
          institutionName: any(named: 'institutionName'),
        ),
      ).thenAnswer((_) async => const Err(UnauthorizedFailure()));
      final result = await SaveManualAccount(accounts)(
        spaceId: 's1',
        accountId: 'a1',
        name: 'PEA',
        kind: AccountKind.investment,
        balance: const Money.eur(100),
      );
      expect(result.failureOrNull, isA<UnauthorizedFailure>());
      verifyNever(accounts.refresh);
    });

    test('tells that the accounts could not be read again', () async {
      when(
        () => accounts.updateManualAccount(
          accountId: any(named: 'accountId'),
          name: any(named: 'name'),
          kind: any(named: 'kind'),
          balance: any(named: 'balance'),
          institutionName: any(named: 'institutionName'),
        ),
      ).thenAnswer((_) async => const Ok(null));
      when(accounts.refresh)
          .thenAnswer((_) async => const Err(NetworkFailure()));
      final result = await SaveManualAccount(accounts)(
        spaceId: 's1',
        accountId: 'a1',
        name: 'PEA',
        kind: AccountKind.investment,
        balance: const Money.eur(100),
      );
      expect(result.failureOrNull, isA<NetworkFailure>());
    });
  });
}
