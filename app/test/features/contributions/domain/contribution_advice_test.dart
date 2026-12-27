import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';
import 'package:zeni/features/contributions/domain/usecases/contribution_advice.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';

final _november = BudgetMonth(2026, 11);
final _december = BudgetMonth(2026, 12);

SpaceMember _member(String id, {int? income}) => SpaceMember(
  userId: id,
  displayName: id,
  isOwner: false,
  trustAll: false,
  joinedAt: DateTime(2026),
  income: income == null ? null : Money.eur(income),
);

ContributionPlan _plan({
  ContributionMode mode = ContributionMode.equal,
  int need = 100000,
  int computed = 98000,
  int dueDay = 5,
  Map<String, int> shares = const {'a': 50000, 'b': 50000},
}) => ContributionPlan(
  mode: mode,
  need: Money.eur(need),
  computed: Money.eur(computed),
  dueDay: dueDay,
  shares: shares.map((userId, cents) => MapEntry(userId, Money.eur(cents))),
);

MemberContribution _paid(
  BudgetMonth month,
  int received, {
  int extra = 0,
  String userId = 'a',
}) => MemberContribution(
  month: month,
  userId: userId,
  expected: null,
  received: Money.eur(received),
  extra: Money.eur(extra),
  dueOn: null,
  arrivedOn: null,
  isLate: false,
);

Contributions _contributions({
  ContributionPlan? plan,
  int? computed,
  List<MemberContribution> members = const [],
}) => Contributions(
  plans: [if (plan != null) (from: _november, plan: plan)],
  need: [
    if (computed != null)
      (kind: NeedKind.budget, itemId: 'b', amount: Money.eur(computed)),
  ],
  members: members,
  transfers: const {},
);

void main() {
  final couple = [_member('a'), _member('b')];

  group('adviceOn', () {
    ContributionAdvice? advice(
      ContributionPlan plan, {
      int? computed,
      List<SpaceMember>? members,
    }) => adviceOn(
      plan,
      computed: computed == null ? null : Money.eur(computed),
      members: members ?? couple,
    );

    test('leaves a plan that fits alone', () {
      expect(advice(_plan()), isNull);
      expect(advice(_plan(), computed: 98000), isNull);
    });

    test('sees who joined and who left', () {
      expect(
        advice(_plan(), members: [...couple, _member('c')]),
        ContributionAdvice.members,
      );
      expect(
        advice(_plan(shares: {'a': 50000}), members: [_member('a')]),
        ContributionAdvice.members,
      );
    });

    test('sees a need that moved by ten euros and a twentieth', () {
      expect(advice(_plan(), computed: 102999), isNull);
      expect(advice(_plan(), computed: 103000), ContributionAdvice.need);
      expect(advice(_plan(), computed: 93000), ContributionAdvice.need);
      expect(
        advice(
          _plan(need: 10000, computed: 10000, shares: {'a': 5000, 'b': 5000}),
          computed: 10999,
        ),
        isNull,
      );
    });

    test('does not compare two currencies', () {
      expect(
        adviceOn(
          _plan(),
          computed: Money(500000, Currency('CHF')),
          members: couple,
        ),
        isNull,
      );
    });

    test('sees the incomes that changed when the parts follow them', () {
      final plan = _plan(
        mode: ContributionMode.incomeRatio,
        shares: {'a': 60000, 'b': 40000},
      );
      List<SpaceMember> incomes(int a, int? b) => [
        _member('a', income: a),
        _member('b', income: b),
      ];

      expect(advice(plan, members: incomes(240000, 160000)), isNull);
      expect(
        advice(plan, members: incomes(160000, 160000)),
        ContributionAdvice.incomes,
      );
      // Someone hid theirs: there is nothing better to propose.
      expect(advice(plan, members: incomes(240000, null)), isNull);
      expect(advice(_plan(), members: incomes(240000, 160000)), isNull);
    });
  });

  test('roundedUp goes to the next ten euros', () {
    expect(roundedUp(const Money.eur(44279)), const Money.eur(45000));
    expect(roundedUp(const Money.eur(45000)), const Money.eur(45000));
    expect(roundedUp(const Money.eur(1)), const Money.eur(1000));
  });

  group('paidBefore', () {
    test('adds up the last month in which something was paid', () {
      final paid = paidBefore(_december, [
        _paid(_december, 90000),
        _paid(_november, 0),
        _paid(_november.previous, 50000, extra: 2000),
        _paid(_november.previous, 40000, userId: 'b'),
        _paid(_november.previous.previous, 10000),
      ]);

      expect(paid?.month, _november.previous);
      expect(paid?.amount, const Money.eur(92000));
    });

    test('is nothing when nobody paid', () {
      expect(paidBefore(_december, const []), isNull);
      expect(paidBefore(_december, [_paid(_december, 90000)]), isNull);
    });
  });

  test('usualDay is the earliest of the most frequent days', () {
    int? usual(List<int> days) =>
        usualDay([for (final day in days) DateTime(2026, 12, day)]);

    expect(usual([]), isNull);
    expect(usual([5]), 5);
    expect(usual([7, 5, 5, 6]), 5);
    expect(usual([5, 3, 3, 5, 7]), 3);
  });

  group('firstProposal', () {
    ContributionStart start(
      Contributions contributions, {
      List<SpaceMember>? members,
      List<int> arrivals = const [],
      ContributionPlan? proposed,
    }) => firstProposal(
      contributions,
      members: members ?? couple,
      current: _december,
      startDay: 1,
      arrivals: [for (final day in arrivals) DateTime(2026, 11, day)],
      proposed: proposed,
    );
    final earners = [
      _member('a', income: 240000),
      _member('b', income: 160000),
    ];

    test('divides what the group plans by income, rounded up', () {
      final (:mode, :need, :dueDay, :shares) = start(
        _contributions(computed: 99120),
        members: earners,
        arrivals: [3, 3, 5],
      );

      expect(mode, ContributionMode.incomeRatio);
      expect(need, const Money.eur(100000));
      expect(dueDay, 3);
      expect(shares, const {'a': Money.eur(60000), 'b': Money.eur(40000)});
    });

    test('divides it equally while an income is missing', () {
      final (:mode, need: _, :dueDay, :shares) = start(
        _contributions(computed: 99120),
      );

      expect(mode, ContributionMode.equal);
      expect(dueDay, 1);
      expect(shares, const {'a': Money.eur(50000), 'b': Money.eur(50000)});
    });

    test('takes what was paid lately when nothing is planned', () {
      expect(
        start(_contributions(members: [_paid(_november, 80000)])).need,
        const Money.eur(80000),
      );
    });

    test('has no need when nothing tells one', () {
      final (:mode, :need, dueDay: _, :shares) = start(_contributions());

      expect(mode, ContributionMode.equal);
      expect(need, isNull);
      expect(shares, isEmpty);
    });

    test('starts from the last plan', () {
      final (:mode, :need, :dueDay, :shares) = start(
        _contributions(
          plan: _plan(
            mode: ContributionMode.custom,
            dueDay: 12,
            shares: {'a': 70000, 'b': 30000},
          ),
          computed: 98000,
        ),
        members: earners,
        arrivals: [3],
      );

      expect(mode, ContributionMode.custom);
      expect(need, const Money.eur(100000));
      expect(dueDay, 12);
      expect(shares, const {'a': Money.eur(70000), 'b': Money.eur(30000)});
    });

    test('keeps chosen parts in proportion when the need moved', () {
      final (:mode, :need, dueDay: _, :shares) = start(
        _contributions(
          plan: _plan(
            mode: ContributionMode.custom,
            shares: {'a': 70000, 'b': 30000},
          ),
          computed: 118500,
        ),
      );

      expect(mode, ContributionMode.custom);
      expect(need, const Money.eur(119000));
      expect(shares, const {'a': Money.eur(83300), 'b': Money.eur(35700)});
    });

    test('forgets the parts chosen for other members', () {
      final three = [...earners, _member('c')];
      final (:mode, need: _, dueDay: _, :shares) = start(
        _contributions(
          plan: _plan(
            mode: ContributionMode.custom,
            shares: {'a': 70000, 'b': 30000},
          ),
        ),
        members: three,
      );

      expect(mode, ContributionMode.equal);
      expect(shares.keys, ['a', 'b', 'c']);
    });

    test('stays equal when the group chose so, whatever the incomes', () {
      expect(
        start(_contributions(plan: _plan()), members: earners).mode,
        ContributionMode.equal,
      );
    });

    test('starts from what another member proposed', () {
      final (:mode, :need, :dueDay, :shares) = start(
        _contributions(plan: _plan(), computed: 98000),
        proposed: _plan(
          mode: ContributionMode.custom,
          need: 120000,
          dueDay: 8,
          shares: {'a': 90000, 'b': 30000},
        ),
      );

      expect(mode, ContributionMode.custom);
      expect(need, const Money.eur(120000));
      expect(dueDay, 8);
      expect(shares, const {'a': Money.eur(90000), 'b': Money.eur(30000)});
    });
  });
}
