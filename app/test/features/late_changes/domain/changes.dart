import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';

/// The parts of a transaction put whole in each of [categories].
List<ChangePart> seenIn(List<String> categories) => [
  for (final category in categories) (categoryId: category, cents: null),
];

SortChange sort(
  String transaction,
  String category, {
  List<String>? seen = const [],
  List<String>? also,
}) => SortChange(
  transactionId: transaction,
  categoryId: category,
  applyToPast: also != null,
  also: also ?? const [],
  seen: seen == null ? null : seenIn(seen),
  spaceId: 's1',
  label: 'Label of $transaction',
  amount: const Money.eur(-1000),
  categoryName: 'Name of $category',
);

SplitChange split(
  String transaction,
  Map<String, int> parts, {
  List<ChangePart>? seen = const [],
}) => SplitChange(
  transactionId: transaction,
  parts: [
    for (final MapEntry(:key, :value) in parts.entries)
      (categoryId: key, cents: value),
  ],
  seen: seen,
  spaceId: 's1',
  label: 'Label of $transaction',
  amount: const Money.eur(-1000),
);

BalanceChange balance(String account, int cents, {int? seen = 100}) =>
    BalanceChange(
      accountId: account,
      balance: Money.eur(cents),
      seenCents: seen,
      spaceId: 's2',
      name: 'Name of $account',
    );

/// [cents] shared with [space], each member of [shares] with a part.
Sharing sharedWith(String space, int cents, [Map<String, int>? shares]) =>
    Sharing(
      spaceId: space,
      cents: cents,
      shares: shares == null
          ? null
          : [
              for (final MapEntry(:key, :value) in shares.entries)
                (userId: key, cents: value),
            ],
    );

ShareChange share(
  String transaction,
  Sharing wanted, {
  Sharing? seen = const Sharing.none(),
}) => ShareChange(
  transactionId: transaction,
  wanted: wanted,
  seen: seen,
  spaceId: 's1',
  label: 'Label of $transaction',
  currency: Currency.eur,
  payerId: 'me',
  balanced: true,
  spaceName: 'Name of the group',
);

SettleChange settle(int cents, {String to = 'u2', List<String>? seen}) =>
    SettleChange(
      spaceId: 'g1',
      fromUser: 'me',
      toUser: to,
      amount: Money.eur(cents),
      seen: seen ?? const [],
      spaceName: 'Name of the group',
      fromName: 'Me',
      toName: 'Name of $to',
    );

final madeAt = DateTime.utc(2026, 12, 16, 10);

WaitingChange waiting(
  String id,
  Change change, {
  ChangeState state = .waiting,
  bool left = false,
  int attempts = 0,
  ChangeWord? word,
  String userId = 'me',
}) => WaitingChange(
  id: id,
  userId: userId,
  madeAt: madeAt,
  change: change,
  state: state,
  left: left,
  attempts: attempts,
  word: word,
);

/// The changes kept, in memory.
class MemoryChanges implements WaitingChangesRepository {
  new([List<WaitingChange> changes = const []]) : queue = [...changes];

  final List<WaitingChange> queue;
  Set<ChangeKind> known = ChangeKind.values.toSet();

  /// The ids, in order, each with its state.
  List<String> get states => [
    for (final change in queue) '${change.id} ${change.state.name}',
  ];

  WaitingChange operator [](String id) =>
      queue.firstWhere((change) => change.id == id);

  @override
  Future<List<WaitingChange>> all() async => [...queue];

  @override
  Stream<List<WaitingChange>> watch() => Stream.value([...queue]);

  @override
  Future<void> add(WaitingChange change) async => queue.add(change);

  @override
  Future<void> replace(WaitingChange change) async =>
      queue[queue.indexWhere((kept) => kept.id == change.id)] = change;

  @override
  Future<void> remove(Iterable<String> ids) async =>
      queue.removeWhere((change) => ids.contains(change.id));

  @override
  Future<bool> replaceUnsent(WaitingChange change) async {
    final index = queue.indexWhere((kept) => kept.id == change.id);
    if (index < 0 || queue[index].left) return false;
    queue[index] = change;
    return true;
  }

  @override
  Future<bool> removeUnsent(String id) async {
    final index = queue.indexWhere((kept) => kept.id == id);
    if (index < 0 || queue[index].left) return false;
    queue.removeAt(index);
    return true;
  }

  @override
  Future<void> mark(
    String id, {
    required ChangeState state,
    ChangeWord? word,
    int? attempts,
  }) async {
    final index = queue.indexWhere((kept) => kept.id == id);
    if (index < 0) return;
    queue[index] = queue[index].copyWith(
      state: state,
      word: word,
      attempts: attempts ?? queue[index].attempts,
    );
  }

  @override
  Future<WaitingChange?> leave(String id) async {
    final index = queue.indexWhere((change) => change.id == id);
    if (index < 0) return null;
    return queue[index] = queue[index].copyWith(state: .sending, left: true);
  }

  @override
  Future<Set<ChangeKind>> kinds() async => known;

  @override
  Stream<Set<ChangeKind>> watchKinds() => Stream.value(known);

  @override
  Future<void> saveKinds(Set<ChangeKind> kinds) async => known = kinds;
}

/// A server that answers what the test says, by change id.
class ScriptedSender implements ChangeSender {
  new(this.answers);

  /// What it answers to each id, in turn; `applied` when nothing is said.
  final Map<String, List<Result<ChangeWord, Failure>>> answers;

  /// The changes it was sent, as they were then.
  final List<WaitingChange> sent = [];

  @override
  Future<Result<ChangeWord, Failure>> send(WaitingChange change) async {
    sent.add(change);
    final script = answers[change.id];
    if (script == null || script.isEmpty) return const Ok(.applied);
    return script.length == 1 ? script.single : script.removeAt(0);
  }
}
