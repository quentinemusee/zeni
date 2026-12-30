import 'package:meta/meta.dart';
import 'package:zeni/core/money/money.dart';

/// The kinds of change the phone may keep while the server is out of reach.
/// Their names are those the server lists in `offline_kinds()`.
enum ChangeKind {
  /// A transaction put in a category.
  sort,

  /// A transaction split between categories.
  split,

  /// The balance of an account kept by hand.
  balance,

  /// The alerts the user has seen.
  read,

  /// An expense shared with a group, divided again, or no longer shared.
  share,

  /// A repayment between two members of a group.
  settle;

  /// The kind the server calls [name], `null` for one this app does not know.
  static ChangeKind? named(String name) =>
      values.where((kind) => kind.name == name).firstOrNull;
}

/// Where a change kept on the phone stands.
enum ChangeState {
  /// Kept, to send.
  waiting,

  /// On its way: the answer is not known yet.
  sending,

  /// Taken by the server; the cache does not show it yet.
  sent,

  /// Not taken: the user has to be told.
  returned,
}

/// What became of a change that was sent.
enum ChangeWord {
  /// Done, or already there.
  applied('applied'),

  /// A choice made by hand elsewhere stays.
  kept('kept'),

  /// The transaction is no longer there, or out of reach.
  goneTransaction('gone_transaction'),

  /// The category was deleted.
  goneCategory('gone_category'),

  /// The account is no longer there, or out of reach.
  goneAccount('gone_account'),

  /// The server no longer takes this change.
  refused('refused'),

  /// Kept on this phone by someone else.
  notYours('not_yours'),

  /// The group is no longer there, or the user left it.
  goneSpace('gone_space'),

  /// Someone it names left the group.
  goneMember('gone_member'),

  /// The server failed each time it was asked: said by the phone.
  failed('failed'),

  /// What was kept can no longer be read: said by the phone.
  lost('lost');

  new(this.wire);

  /// The word as the server writes it.
  final String wire;

  /// The word written [wire], `null` for one this app does not know.
  static ChangeWord? of(String? wire) =>
      values.where((word) => word.wire == wire).firstOrNull;
}

/// A part of a transaction: its category and, when it matters, its amount in
/// cents.
typedef ChangePart = ({String categoryId, int? cents});

/// What the user asked for.
@immutable
sealed class Change {
  /// Creates a change.
  const new();

  static const _version = 1;
  static final _currency = RegExp(r'^[A-Z]{3}$');

  /// Its kind, `null` when nothing can be sent.
  ChangeKind? get kind;

  /// What it changes: two changes of one target follow each other.
  String get target;

  /// The transaction or the account the user sees it on. Changes about one
  /// thing are sent in the order they were made, even of several targets.
  String get about => target;

  /// Whether it adds something instead of setting it: another one of its
  /// target neither replaces it nor makes it pointless.
  bool get adds => false;

  /// The space whose figures it moves, if any.
  String? get spaceId;

  /// Every space whose figures it moves.
  Set<String> get spaceIds => {?spaceId};

  /// What is kept on the phone.
  Map<String, Object?> toJson();

  /// Reads what [toJson] wrote; [LostChanges] when it cannot be read.
  static Change fromJson(Object? json) => switch (json) {
    {
      'v': _version,
      'kind': 'sort',
      'transaction_id': final String transactionId,
      'category_id': final String categoryId,
      'apply_to_past': final bool applyToPast,
      'also': final List<Object?> also,
      'space_id': final String spaceId,
      'label': final String label,
      'amount_cents': final int cents,
      'currency': final String currency,
      'category_name': final String categoryName,
    }
        when _currency.hasMatch(currency) =>
      SortChange(
        transactionId: transactionId,
        categoryId: categoryId,
        applyToPast: applyToPast,
        also: also.whereType<String>().toList(),
        seen: _parts(json['seen']),
        spaceId: spaceId,
        label: label,
        amount: Money(cents, Currency.fromCode(currency)),
        categoryName: categoryName,
      ),
    {
      'v': _version,
      'kind': 'split',
      'transaction_id': final String transactionId,
      'parts': final List<Object?> parts,
      'space_id': final String spaceId,
      'label': final String label,
      'amount_cents': final int cents,
      'currency': final String currency,
    }
        when _currency.hasMatch(currency) =>
      SplitChange(
        transactionId: transactionId,
        parts: _parts(parts)!,
        seen: _parts(json['seen']),
        spaceId: spaceId,
        label: label,
        amount: Money(cents, Currency.fromCode(currency)),
      ),
    {
      'v': _version,
      'kind': 'balance',
      'account_id': final String accountId,
      'balance_cents': final int cents,
      'currency': final String currency,
      'space_id': final String spaceId,
      'name': final String name,
    }
        when _currency.hasMatch(currency) =>
      BalanceChange(
        accountId: accountId,
        balance: Money(cents, Currency.fromCode(currency)),
        seenCents: switch (json['seen_cents']) {
          final int seen => seen,
          _ => null,
        },
        spaceId: spaceId,
        name: name,
      ),
    {
      'v': _version,
      'kind': 'share',
      'transaction_id': final String transactionId,
      'wanted': final Map<String, Object?> wanted,
      'space_id': final String spaceId,
      'label': final String label,
      'currency': final String currency,
      'payer_id': final String payerId,
      'balanced': final bool balanced,
      'space_name': final String spaceName,
    }
        when _currency.hasMatch(currency) =>
      ShareChange(
        transactionId: transactionId,
        wanted: Sharing.fromJson(wanted),
        seen: switch (json['seen']) {
          final Map<String, Object?> seen => Sharing.fromJson(seen),
          _ => null,
        },
        spaceId: spaceId,
        label: label,
        currency: Currency.fromCode(currency),
        payerId: payerId,
        balanced: balanced,
        spaceName: spaceName,
      ),
    {
      'v': _version,
      'kind': 'settle',
      'space_id': final String spaceId,
      'from_user': final String fromUser,
      'to_user': final String toUser,
      'amount_cents': final int cents,
      'currency': final String currency,
      'seen': final List<Object?> seen,
      'space_name': final String spaceName,
      'from_name': final String fromName,
      'to_name': final String toName,
    }
        when _currency.hasMatch(currency) =>
      SettleChange(
        spaceId: spaceId,
        fromUser: fromUser,
        toUser: toUser,
        amount: Money(cents, Currency.fromCode(currency)),
        seen: seen.whereType<String>().toList(),
        spaceName: spaceName,
        fromName: fromName,
        toName: toName,
      ),
    {'v': _version, 'kind': 'read', 'until': final String until}
        when DateTime.tryParse(until) != null =>
      ReadChange(DateTime.parse(until)),
    _ => const LostChanges(),
  };

  static List<ChangePart>? _parts(Object? json) => json is! List<Object?>
      ? null
      : [
          for (final part in json)
            if (part case {'category_id': final String categoryId})
              (
                categoryId: categoryId,
                cents: switch (part['amount_cents']) {
                  final int cents => cents,
                  _ => null,
                },
              ),
        ];

  /// The parts as the server reads them.
  static List<Map<String, Object?>>? partsToJson(List<ChangePart>? parts) =>
      parts == null
      ? null
      : [
          for (final part in parts)
            {'category_id': part.categoryId, 'amount_cents': ?part.cents},
        ];

  /// Whether [a] and [b] hold the same parts, whatever their order; the
  /// amounts only count when both tell them.
  static bool sameParts(List<ChangePart> a, List<ChangePart> b) {
    final whole =
        a.every((part) => part.cents != null) &&
        b.every((part) => part.cents != null);
    List<String> sorted(List<ChangePart> parts) => [
      for (final part in parts)
        if (whole) '${part.categoryId} ${part.cents}' else part.categoryId,
    ]..sort();
    return sorted(a).join('\n') == sorted(b).join('\n');
  }
}

/// A change of the parts of a transaction.
sealed class PartsChange extends Change {
  /// Creates the change.
  const new();

  /// The transaction.
  String get transactionId;

  /// The parts the screen showed; `null` puts the choice above one made by
  /// hand meanwhile.
  List<ChangePart>? get seen;

  /// The parts this change leaves.
  List<ChangePart> get wanted;

  /// What the transaction is called.
  String get label;

  /// Its amount.
  Money get amount;

  @override
  String get spaceId;

  @override
  String get target => transactionId;

  /// The same change, made on a screen that showed [seen].
  PartsChange withSeen(List<ChangePart>? seen);
}

/// A transaction put in a category.
final class SortChange extends PartsChange {
  /// Creates the change.
  const new({
    required this.transactionId,
    required this.categoryId,
    required this.applyToPast,
    required this.seen,
    required this.spaceId,
    required this.label,
    required this.amount,
    required this.categoryName,
    this.also = const [],
  });

  @override
  final String transactionId;

  /// The category chosen.
  final String categoryId;

  /// Whether those that read alike follow.
  final bool applyToPast;

  /// Those the screen named as following: they show the category while the
  /// change waits. The server decides which ones do follow.
  final List<String> also;

  @override
  final List<ChangePart>? seen;

  @override
  final String spaceId;

  @override
  final String label;

  @override
  final Money amount;

  /// What the category is called.
  final String categoryName;

  @override
  ChangeKind get kind => .sort;

  @override
  List<ChangePart> get wanted => [(categoryId: categoryId, cents: null)];

  @override
  SortChange withSeen(List<ChangePart>? seen) => SortChange(
    transactionId: transactionId,
    categoryId: categoryId,
    applyToPast: applyToPast,
    also: also,
    seen: seen,
    spaceId: spaceId,
    label: label,
    amount: amount,
    categoryName: categoryName,
  );

  @override
  Map<String, Object?> toJson() => {
    'v': Change._version,
    'kind': 'sort',
    'transaction_id': transactionId,
    'category_id': categoryId,
    'apply_to_past': applyToPast,
    'also': also,
    'seen': Change.partsToJson(seen),
    'space_id': spaceId,
    'label': label,
    'amount_cents': amount.cents,
    'currency': amount.currency.code,
    'category_name': categoryName,
  };
}

/// A transaction split between categories.
final class SplitChange extends PartsChange {
  /// Creates the change.
  const new({
    required this.transactionId,
    required this.parts,
    required this.seen,
    required this.spaceId,
    required this.label,
    required this.amount,
  });

  @override
  final String transactionId;

  /// Its parts from now on, each with its amount.
  final List<ChangePart> parts;

  @override
  final List<ChangePart>? seen;

  @override
  final String spaceId;

  @override
  final String label;

  @override
  final Money amount;

  @override
  ChangeKind get kind => .split;

  @override
  List<ChangePart> get wanted => parts;

  @override
  SplitChange withSeen(List<ChangePart>? seen) => SplitChange(
    transactionId: transactionId,
    parts: parts,
    seen: seen,
    spaceId: spaceId,
    label: label,
    amount: amount,
  );

  @override
  Map<String, Object?> toJson() => {
    'v': Change._version,
    'kind': 'split',
    'transaction_id': transactionId,
    'parts': Change.partsToJson(parts),
    'seen': Change.partsToJson(seen),
    'space_id': spaceId,
    'label': label,
    'amount_cents': amount.cents,
    'currency': amount.currency.code,
  };
}

/// The balance of an account kept by hand.
final class BalanceChange extends Change {
  /// Creates the change.
  const new({
    required this.accountId,
    required this.balance,
    required this.seenCents,
    required this.spaceId,
    required this.name,
  });

  /// The account.
  final String accountId;

  /// Its balance from now on.
  final Money balance;

  /// The balance the screen showed; `null` puts this one above a balance
  /// noted meanwhile.
  final int? seenCents;

  @override
  final String spaceId;

  /// What the account is called.
  final String name;

  @override
  ChangeKind get kind => .balance;

  @override
  String get target => accountId;

  /// The same change, made on a screen that showed [seenCents].
  BalanceChange withSeen(int? seenCents) => BalanceChange(
    accountId: accountId,
    balance: balance,
    seenCents: seenCents,
    spaceId: spaceId,
    name: name,
  );

  @override
  Map<String, Object?> toJson() => {
    'v': Change._version,
    'kind': 'balance',
    'account_id': accountId,
    'balance_cents': balance.cents,
    'currency': balance.currency.code,
    'seen_cents': seenCents,
    'space_id': spaceId,
    'name': name,
  };
}

/// The alerts the user has seen.
final class ReadChange extends Change {
  /// Creates the change: everything up to [until] is read.
  const new(this.until);

  /// When the last alert seen was made.
  final DateTime until;

  @override
  ChangeKind get kind => .read;

  @override
  String get target => 'inbox';

  @override
  String? get spaceId => null;

  @override
  Map<String, Object?> toJson() => {
    'v': Change._version,
    'kind': 'read',
    'until': until.toUtc().toIso8601String(),
  };
}

/// How an expense is shared: with which group, how much of it, and how it is
/// divided.
@immutable
final class Sharing {
  /// Shared with [spaceId], divided by [shares].
  const new({
    required String this.spaceId,
    required int this.cents,
    this.shares,
  });

  /// Not shared.
  const new none() : spaceId = null, cents = null, shares = null;

  /// Reads what [toJson] wrote.
  factory fromJson(Map<String, Object?> json) => switch (json) {
    {'space_id': final String spaceId, 'amount_cents': final int cents} =>
      Sharing(
        spaceId: spaceId,
        cents: cents,
        shares: switch (json['shares']) {
          final List<Object?> shares => [
            for (final share in shares)
              if (share case {
                'user_id': final String userId,
                'amount_cents': final int cents,
              })
                (userId: userId, cents: cents),
          ],
          _ => null,
        },
      ),
    _ => const Sharing.none(),
  };

  /// The group, `null` when it is not shared.
  final String? spaceId;

  /// The shared part, of the sign of the transaction.
  final int? cents;

  /// What each member owes of it; `null` for the split of the group, that
  /// the server works out.
  final List<({String userId, int cents})>? shares;

  /// Whether it is shared at all.
  bool get isShared => spaceId != null;

  /// Whether the same part goes to the same group, however it is divided.
  bool hasPartOf(Sharing other) =>
      spaceId == other.spaceId && cents == other.cents;

  /// Whether it is known to be the same as [other], parts included.
  bool sameAs(Sharing other) => hasPartOf(other) && _parts == other._parts;

  String? get _parts {
    final parts = [
      for (final (:userId, :cents) in shares ?? const <Never>[])
        if (cents != 0) '$userId $cents',
    ]..sort();
    return shares == null ? null : parts.join('\n');
  }

  /// Itself, as the server reads it: nothing when it is not shared.
  Map<String, Object?> toJson() => {
    'space_id': ?spaceId,
    'amount_cents': ?cents,
    if (shares case final shares?)
      'shares': [
        for (final (:userId, :cents) in shares)
          {'user_id': userId, 'amount_cents': cents},
      ],
  };
}

/// An expense of the user shared with a group, divided again, or taken back:
/// how it is shared from now on.
final class ShareChange extends Change {
  /// Creates the change.
  const new({
    required this.transactionId,
    required this.wanted,
    required this.seen,
    required this.spaceId,
    required this.label,
    required this.currency,
    required this.payerId,
    required this.balanced,
    required this.spaceName,
  });

  /// The transaction.
  final String transactionId;

  /// How it is shared from now on.
  final Sharing wanted;

  /// How the screen showed it; `null` puts this above what was done
  /// elsewhere meanwhile.
  final Sharing? seen;

  /// The space of the user the transaction belongs to.
  @override
  final String spaceId;

  /// What the transaction is called.
  final String label;

  /// Its currency.
  final Currency currency;

  /// The user, who paid it.
  final String payerId;

  /// Whether the group makes debts of it.
  final bool balanced;

  /// What the group is called: the one that gets it, or that loses it.
  final String spaceName;

  /// Whether the transaction keeps its parts and its categories: only the
  /// shares of the members change.
  bool get keepsParts => wanted.isShared && (seen?.hasPartOf(wanted) ?? false);

  @override
  ChangeKind get kind => .share;

  /// Not the transaction alone: sorting it is another change, that this one
  /// neither replaces nor makes pointless.
  @override
  String get target => 'share/$transactionId';

  @override
  String get about => transactionId;

  @override
  Set<String> get spaceIds => {spaceId, ?seen?.spaceId, ?wanted.spaceId};

  /// The same change, made on a screen that showed [seen].
  ShareChange withSeen(Sharing? seen) => ShareChange(
    transactionId: transactionId,
    wanted: wanted,
    seen: seen,
    spaceId: spaceId,
    label: label,
    currency: currency,
    payerId: payerId,
    balanced: balanced,
    spaceName: spaceName,
  );

  @override
  Map<String, Object?> toJson() => {
    'v': Change._version,
    'kind': 'share',
    'transaction_id': transactionId,
    'wanted': wanted.toJson(),
    'seen': seen?.toJson(),
    'space_id': spaceId,
    'label': label,
    'currency': currency.code,
    'payer_id': payerId,
    'balanced': balanced,
    'space_name': spaceName,
  };
}

/// A repayment between two members of a group.
final class SettleChange extends Change {
  /// Creates the change.
  const new({
    required this.spaceId,
    required this.fromUser,
    required this.toUser,
    required this.amount,
    required this.seen,
    required this.spaceName,
    required this.fromName,
    required this.toName,
  });

  /// The group.
  @override
  final String spaceId;

  /// Who paid.
  final String fromUser;

  /// Who was paid.
  final String toUser;

  /// How much.
  final Money amount;

  /// The repayments from the one to the other the screen showed. Another one
  /// the server has may be the same payment: the user then tells.
  final List<String> seen;

  /// What the group is called.
  final String spaceName;

  /// What who paid is called.
  final String fromName;

  /// What who was paid is called.
  final String toName;

  @override
  bool get adds => true;

  /// The debt between [from] and [to] in [spaceId]: one repayment of it
  /// waits at a time.
  static String debt(
    String spaceId,
    String from,
    String to,
    Currency currency,
  ) => 'settle/$spaceId/$from/$to/${currency.code}';

  @override
  ChangeKind get kind => .settle;

  @override
  String get target => debt(spaceId, fromUser, toUser, amount.currency);

  /// The same change, made on a screen that showed [seen].
  SettleChange withSeen(List<String> seen) => SettleChange(
    spaceId: spaceId,
    fromUser: fromUser,
    toUser: toUser,
    amount: amount,
    seen: seen,
    spaceName: spaceName,
    fromName: fromName,
    toName: toName,
  );

  @override
  Map<String, Object?> toJson() => {
    'v': Change._version,
    'kind': 'settle',
    'space_id': spaceId,
    'from_user': fromUser,
    'to_user': toUser,
    'amount_cents': amount.cents,
    'currency': amount.currency.code,
    'seen': seen,
    'space_name': spaceName,
    'from_name': fromName,
    'to_name': toName,
  };
}

/// Changes that were kept and can no longer be read.
final class LostChanges extends Change {
  /// Creates the mark they leave.
  const new();

  @override
  ChangeKind? get kind => null;

  @override
  String get target => 'lost';

  @override
  String? get spaceId => null;

  @override
  Map<String, Object?> toJson() => const {};
}

/// A change kept on the phone, and where it stands.
@immutable
final class WaitingChange {
  /// Creates a change that waits.
  const new({
    required this.id,
    required this.userId,
    required this.madeAt,
    required this.change,
    this.state = .waiting,
    this.left = false,
    this.attempts = 0,
    this.word,
  });

  /// The id the phone made for it: the server takes it once.
  final String id;

  /// The user who made it: nobody else sends it.
  final String userId;

  /// When the user made it.
  final DateTime madeAt;

  /// What the user asked for.
  final Change change;

  /// Where it stands.
  final ChangeState state;

  /// Whether it may have reached the server: it can no longer be taken back,
  /// nor changed.
  final bool left;

  /// How many times the server failed on it.
  final int attempts;

  /// What became of it, once known.
  final ChangeWord? word;

  /// What it changes.
  String get target => change.target;

  /// The transaction or the account the user sees it on.
  String get about => change.about;

  /// Whether the screens show it above what the server said: it is not
  /// refused, and the cache does not have it yet.
  bool get isLive => state != .returned;

  /// Whether it counts among the changes the user is told about: the alerts
  /// read are not.
  bool get isTold => change is! ReadChange;

  /// The same change in another state.
  WaitingChange copyWith({
    Change? change,
    ChangeState? state,
    bool? left,
    int? attempts,
    ChangeWord? word,
  }) => WaitingChange(
    id: id,
    userId: userId,
    madeAt: madeAt,
    change: change ?? this.change,
    state: state ?? this.state,
    left: left ?? this.left,
    attempts: attempts ?? this.attempts,
    word: word ?? this.word,
  );

  @override
  String toString() => 'WaitingChange($id, ${change.kind}, $state, $word)';
}
