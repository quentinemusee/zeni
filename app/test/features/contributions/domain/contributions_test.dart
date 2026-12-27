import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';

final _november = BudgetMonth(2026, 11);
final _december = BudgetMonth(2026, 12);
final _january = BudgetMonth(2027, 1);

ContributionPlan _plan(int need) => ContributionPlan(
  mode: ContributionMode.equal,
  need: Money.eur(need),
  computed: Money.eur(need),
  dueDay: 5,
  shares: const {},
);

MemberContribution _part(
  BudgetMonth month, {
  String userId = 'camille',
  int? expected = 60000,
  int received = 0,
  DateTime? arrivedOn,
  bool isLate = false,
}) => MemberContribution(
  month: month,
  userId: userId,
  expected: expected == null ? null : Money.eur(expected),
  received: Money.eur(received),
  extra: const Money.eur(0),
  dueOn: DateTime(month.year, month.month, 5),
  arrivedOn: arrivedOn,
  isLate: isLate,
);

Contributions _contributions({
  List<({BudgetMonth from, ContributionPlan? plan})> plans = const [],
  List<NeedItem> need = const [],
  List<MemberContribution> members = const [],
  Map<String, ContributionTransfer> transfers = const {},
}) => Contributions(
  plans: plans,
  need: need,
  members: members,
  transfers: transfers,
);

void main() {
  group('MemberContribution.missing', () {
    test('is what is still to come', () {
      expect(_part(_december).missing, const Money.eur(60000));
      expect(_part(_december, received: 25000).missing, const Money.eur(35000));
    });

    test('is nothing once it arrived, rounded down or not', () {
      expect(
        _part(
          _december,
          received: 59950,
          arrivedOn: DateTime(2026, 12, 3),
        ).missing,
        const Money.eur(0),
      );
      expect(
        _part(_december, expected: null, received: 100).missing,
        const Money.eur(0),
      );
    });
  });

  group('Contributions', () {
    test('finds the plan of a month', () {
      final first = _plan(80000);
      final second = _plan(100000);
      final contributions = _contributions(
        plans: [(from: _january, plan: second), (from: _november, plan: first)],
      );

      expect(contributions.latestPlan, second);
      expect(contributions.planOf(_january.next), second);
      expect(contributions.planOf(_december), first);
      expect(contributions.planOf(_november.previous), isNull);
    });

    test('has no plan any more once it stopped', () {
      final contributions = _contributions(
        plans: [
          (from: _january, plan: null),
          (from: _november, plan: _plan(80000)),
        ],
      );

      expect(contributions.latestPlan, isNull);
      expect(contributions.planOf(_january), isNull);
      expect(contributions.planOf(_december), isNotNull);
      expect(_contributions().latestPlan, isNull);
    });

    test('adds up what the group plans', () {
      expect(_contributions().computed, isNull);
      expect(
        _contributions(
          need: const [
            (kind: NeedKind.budget, itemId: 'b', amount: Money.eur(30000)),
            (kind: NeedKind.savings, itemId: 's', amount: Money.eur(10000)),
          ],
        ).computed,
        const Money.eur(40000),
      );
    });

    test('knows its currency from whatever it has', () {
      final swiss = Currency('CHF');
      expect(_contributions().currency, Currency.eur);
      expect(
        _contributions(
          need: [(kind: NeedKind.budget, itemId: 'b', amount: Money(1, swiss))],
        ).currency,
        swiss,
      );
      expect(
        _contributions(
          plans: [
            (
              from: _december,
              plan: ContributionPlan(
                mode: ContributionMode.equal,
                need: Money(100, swiss),
                computed: Money(100, swiss),
                dueDay: 5,
                shares: const {},
              ),
            ),
          ],
        ).currency,
        swiss,
      );
      expect(
        _contributions(
          members: [
            MemberContribution(
              month: _december,
              userId: null,
              expected: null,
              received: Money(100, swiss),
              extra: Money(0, swiss),
              dueOn: null,
              arrivedOn: null,
              isLate: false,
            ),
          ],
        ).currency,
        swiss,
      );
    });

    test('tells the parts of a month', () {
      final parts = [
        _part(_december),
        _part(_december, userId: 'alex'),
        _part(_november),
      ];

      expect(_contributions(members: parts).of(_december), [
        parts[0],
        parts[1],
      ]);
    });

    test('lists the transfers someone has to name', () {
      ContributionTransfer transfer(String id, TransferOrigin origin) => (
        transactionId: id,
        origin: origin,
        userId: null,
        month: null,
        isExtra: false,
      );

      expect(
        _contributions(
          transfers: {
            'a': transfer('a', TransferOrigin.member),
            'b': transfer('b', TransferOrigin.unknown),
            'c': transfer('c', TransferOrigin.elsewhere),
          },
        ).unknownTransfers,
        ['b'],
      );
    });
  });

  group('lateOf', () {
    MemberContribution? late(List<MemberContribution> parts) =>
        _contributions(members: parts).lateOf('camille', current: _december);

    test('is the part of the user that did not arrive', () {
      final mine = _part(_december, isLate: true);

      expect(
        late([
          _part(_january),
          _part(_december, userId: 'alex', isLate: true),
          mine,
        ]),
        mine,
      );
    });

    test('goes back to the month before, no further', () {
      final november = _part(_november, isLate: true);

      expect(late([_part(_december), november]), november);
      expect(late([_part(_november.previous, isLate: true)]), isNull);
      expect(late(const []), isNull);
    });

    test('is over once a later part arrived', () {
      expect(
        late([
          _part(_december, received: 60000, arrivedOn: DateTime(2026, 12, 3)),
          _part(_november, isLate: true),
        ]),
        isNull,
      );
    });
  });
}
