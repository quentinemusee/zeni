import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/sharing/domain/entities/account_visibility.dart';
import 'package:zeni/features/sharing/domain/entities/common_account.dart';
import 'package:zeni/features/sharing/domain/entities/invitation.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/domain/usecases/sharing_changes.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

import '../../../helpers/fakes.dart';

SpaceMember member(String id, {bool trustAll = false}) => SpaceMember(
  userId: id,
  displayName: id,
  isOwner: id == 'a',
  trustAll: trustAll,
  joinedAt: DateTime(2026),
);

SpaceRequest request({
  SpaceRequestStatus status = SpaceRequestStatus.pending,
  SpaceRequestKind kind = SpaceRequestKind.budget,
  Map<String, Object?> payload = const {'amount_cents': 100},
  Map<String, bool> votes = const {'a': true},
}) => SpaceRequest(
  id: 'r1',
  spaceId: 's1',
  kind: kind,
  payload: payload,
  status: status,
  createdBy: 'a',
  createdAt: DateTime(2026),
  votes: votes,
);

void main() {
  group('members', () {
    test('a change waits for a member who does not trust all', () {
      expect(changeNeedsAgreement([member('a'), member('b')], 'a'), isTrue);
      expect(
        changeNeedsAgreement([member('a'), member('b', trustAll: true)], 'a'),
        isFalse,
      );
      expect(changeNeedsAgreement([member('a')], 'a'), isFalse);
    });

    test('compare by value', () {
      expect(member('a'), member('a'));
      expect(member('a').hashCode, member('a').hashCode);
      expect(member('a'), isNot(member('a', trustAll: true)));
    });

    test('change their income without anything else', () {
      const income = Money.eur(240000);
      final earner = member('a', trustAll: true).withIncome(income);

      expect(earner.income, income);
      expect(earner, isNot(member('a', trustAll: true)));
      expect(earner.withIncome(null), member('a', trustAll: true));
    });
  });

  test('a space shows its accounts and those made visible there', () {
    const visibilities = {
      (accountId: 'x', spaceId: 's'): AccountVisibility.balance,
      (accountId: 'y', spaceId: 's'): AccountVisibility.full,
    };
    bool shown(String account, String owner, {bool details = false}) =>
        accountShownIn(
          accountId: account,
          accountSpaceId: owner,
          spaceId: 's',
          visibilities: visibilities,
          details: details,
        );
    expect(shown('own', 's', details: true), isTrue);
    expect(shown('x', 'p'), isTrue);
    expect(shown('x', 'p', details: true), isFalse);
    expect(shown('y', 'p', details: true), isTrue);
    expect(shown('z', 'p'), isFalse);
  });

  test('a common account is fed by its connection and its sources', () {
    const sources = [
      (accountId: 'joint', ownerId: 'bob'),
      (accountId: 'joint', ownerId: 'carol'),
    ];
    bool feeds(String user, {String? connection}) => feedsAccount(
      accountId: 'joint',
      connectionId: connection,
      ownConnections: const {'alice-bank'},
      sources: sources,
      userId: user,
    );
    expect(feeds('alice', connection: 'alice-bank'), isTrue);
    expect(feeds('bob', connection: 'other-bank'), isTrue);
    expect(feeds('dan', connection: 'other-bank'), isFalse);
    expect(feeds('dan'), isFalse);
    expect(feederCount('joint', sources), 3);
    expect(hasOneSource('joint', sources), isFalse);
    expect(hasOneSource('alone', sources), isTrue);
  });

  group('requests', () {
    test('know what they delete and who still answers', () {
      expect(request().isDeletion, isFalse);
      expect(request(payload: const {'deleted': true}).isDeletion, isTrue);
      expect(request().awaits('b'), isTrue);
      expect(request().awaits('a'), isFalse);
      expect(request(votes: const {'b': true}).awaits('b'), isFalse);
      expect(request(status: SpaceRequestStatus.applied).awaits('b'), isFalse);
    });

    test('an applied change is undone by who it did without', () {
      final applied = request(status: SpaceRequestStatus.applied);
      expect(applied.canBeRevertedBy('b'), isTrue);
      expect(applied.canBeRevertedBy('a'), isFalse);
      expect(
        request(
          status: SpaceRequestStatus.applied,
          votes: const {'b': true},
        ).canBeRevertedBy('b'),
        isFalse,
      );
      expect(request().canBeRevertedBy('b'), isFalse);
      expect(
        request(
          status: SpaceRequestStatus.applied,
          kind: SpaceRequestKind.combinedView,
        ).canBeRevertedBy('b'),
        isFalse,
      );
      expect(
        request(
          status: SpaceRequestStatus.applied,
          kind: SpaceRequestKind.accountMerge,
        ).canBeRevertedBy('b'),
        isFalse,
      );
    });

    test('compare by id, status and votes', () {
      expect(request(), request());
      expect(request().hashCode, request().hashCode);
      expect(request(), isNot(request(votes: const {'a': false})));
      expect(request(), isNot(request(votes: const {})));
    });
  });

  group('invitations', () {
    const token =
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';

    test('link to the App Link of each flavor', () {
      expect(
        invitationLink(token, dev: true).toString(),
        'https://zeni-83bc3.web.app/dev/invite?t=$token',
      );
      expect(invitationPath(dev: false), '/invite');
    });

    test('find the token in a link or alone', () {
      expect(
        invitationToken(invitationLink(token, dev: false).toString()),
        token,
      );
      expect(invitationToken('  $token '), token);
      expect(invitationToken('nothing here'), isNull);
    });

    test('preview a space', () {
      // Built at run time, for the coverage of the constructor.
      // ignore: prefer_const_constructors
      final preview = InvitationPreview(
        spaceId: 's',
        spaceName: 'Home',
        memberCount: 2,
        isMember: false,
        invitedBy: 'Léa',
      );
      expect(preview.spaceName, 'Home');
    });
  });

  group('SharingChanges', () {
    late MockSharingRepository sharing;
    late MockSpacesRepository spaces;
    late SharingChanges changes;

    setUp(() {
      sharing = emptySharingRepository();
      spaces = MockSpacesRepository();
      changes = SharingChanges(sharing, spaces);
      when(spaces.refresh).thenAnswer((_) async => const Ok(null));
    });

    test('checks the name of a space', () {
      expect(SharingChanges.validName('  Home '), 'Home');
      expect(SharingChanges.validName('  '), isNull);
      expect(SharingChanges.validName('x' * 51), isNull);
    });

    test('creates a space, then refreshes the spaces', () async {
      when(() => sharing.createSharedSpace('Home'))
          .thenAnswer((_) async => const Ok('s2'));
      expect((await changes.create(' Home ')).valueOrNull, 's2');
      verify(spaces.refresh).called(1);
      expect(
        (await changes.create(' ')).failureOrNull,
        isA<InvalidInputFailure>(),
      );
      when(() => sharing.createSharedSpace('Fail'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect((await changes.create('Fail')).isOk, isFalse);
    });

    test('joins, renames and leaves', () async {
      when(() => sharing.acceptInvitation('t'))
          .thenAnswer((_) async => const Ok('s2'));
      when(() => sharing.acceptInvitation('bad'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      when(() => sharing.renameSpace('s2', 'New'))
          .thenAnswer((_) async => const Ok(null));
      when(() => sharing.leaveSpace('s2'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect((await changes.join('t')).valueOrNull, 's2');
      expect((await changes.join('bad')).isOk, isFalse);
      expect((await changes.rename('s2', ' New ')).isOk, isTrue);
      expect(
        (await changes.rename('s2', '')).failureOrNull,
        isA<InvalidInputFailure>(),
      );
      expect((await changes.leave('s2')).isOk, isFalse);
      verify(spaces.refresh).called(2);
    });

    test('a refresh failure after a change is reported', () async {
      when(spaces.refresh).thenAnswer((_) async => const Err(NetworkFailure()));
      when(() => sharing.createSharedSpace('Home'))
          .thenAnswer((_) async => const Ok('s2'));
      when(() => sharing.acceptInvitation('t'))
          .thenAnswer((_) async => const Ok('s2'));
      expect((await changes.create('Home')).isOk, isFalse);
      expect((await changes.join('t')).isOk, isFalse);
    });

    test('changes a space, then refreshes it and the spaces', () async {
      when(() => sharing.setTrustAll('s1', trust: true))
          .thenAnswer((_) async => const Ok(null));
      expect(
        (await changes.inSpace(
          's1',
          (s) => s.setTrustAll('s1', trust: true),
        )).isOk,
        isTrue,
      );
      verify(() => sharing.refresh('s1')).called(1);
      verify(spaces.refresh).called(1);

      when(() => sharing.cancel('r'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect((await changes.inSpace('s1', (s) => s.cancel('r'))).isOk, isFalse);
      when(() => sharing.refresh('s1'))
          .thenAnswer((_) async => const Err(NetworkFailure()));
      expect(
        (await changes.inSpace(
          's1',
          (s) => s.setTrustAll('s1', trust: true),
        )).isOk,
        isFalse,
      );
    });
  });

  test('a space compares its shared settings', () {
    const space = Space(id: 's', kind: SpaceKind.shared, name: 'Home');
    const combined = Space(
      id: 's',
      kind: SpaceKind.shared,
      name: 'Home',
      combinedView: true,
    );
    expect(space, isNot(combined));
    expect(space.hashCode, isNot(combined.hashCode));
    expect(space.sharedExpenseMode, SharedExpenseMode.commonBalanced);
  });
}
