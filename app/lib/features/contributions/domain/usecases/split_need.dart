import 'package:zeni/core/money/money.dart';
import 'package:zeni/features/sharing/domain/entities/space_member.dart';

/// Divides [need] in proportion to [weights], by user id, as
/// `private.contribution_shares` does: the form shows the parts before the
/// server is asked for them.
///
/// In whole euros when [need] is one. What the division leaves goes to the
/// largest remainders, ties by user id. `null` when nothing weighs.
Map<String, Money>? splitNeed(Money need, Map<String, int> weights) {
  // Large amounts times large incomes do not fit in an int.
  final total = weights.values.fold(
    BigInt.zero,
    (sum, weight) => sum + BigInt.from(weight),
  );
  if (total == BigInt.zero) return null;
  final unit = need.cents % 100 == 0 ? 100 : 1;
  final units = BigInt.from(need.cents ~/ unit);
  final parts = [
    for (final MapEntry(:key, :value) in weights.entries)
      (
        userId: key,
        base: (units * BigInt.from(value) ~/ total).toInt(),
        remainder: units * BigInt.from(value) % total,
      ),
  ];
  final given = parts.fold(0, (sum, part) => sum + part.base);
  final served = [...parts]
    ..sort((a, b) {
      final larger = b.remainder.compareTo(a.remainder);
      return larger != 0 ? larger : a.userId.compareTo(b.userId);
    });
  final extra = {
    for (final part in served.take(units.toInt() - given)) part.userId,
  };
  return {
    for (final part in parts)
      part.userId: Money(
        (part.base + (extra.contains(part.userId) ? 1 : 0)) * unit,
        need.currency,
      ),
  };
}

/// Divides [need] in equal parts between [members].
Map<String, Money> splitEqually(Money need, List<SpaceMember> members) =>
    splitNeed(need, {for (final member in members) member.userId: 1}) ??
    const {};

/// Divides [need] as [shares] did what they add up to, by user id: in equal
/// parts when they are all zero.
Map<String, Money> splitLike(Map<String, Money> shares, {required Money need}) {
  final total = shares.values.fold(0, (sum, share) => sum + share.cents);
  // Divided again in whole euros, parts chosen to the cent would move.
  if (total == need.cents) return shares;
  return splitNeed(need, {
        for (final MapEntry(:key, :value) in shares.entries) key: value.cents,
      }) ??
      splitNeed(need, {for (final userId in shares.keys) userId: 1}) ??
      const {};
}

/// [shares] once [userId] pays [share]: the others divide the rest as they
/// did. Someone alone pays everything, and nobody pays more than that.
Map<String, Money> withShare(
  Map<String, Money> shares,
  String userId,
  Money share,
) {
  if (shares.length < 2) return shares;
  final need = shares.values.reduce((sum, share) => sum + share);
  final part = share.compareTo(need) > 0 ? need : share;
  return {
    ...splitLike({...shares}..remove(userId), need: need - part),
    userId: part,
  };
}

/// The part of [need] a finger that points at [cents] means: a round amount,
/// among a hundred at most, or all of it at the very end.
Money partAt(int cents, {required Money need}) {
  if (cents >= need.cents) return need;
  var step = 100;
  for (var times = 5; step * 100 < need.cents; times = times == 5 ? 2 : 5) {
    step *= times;
  }
  final part = Money((cents / step).round() * step, need.currency);
  return part.compareTo(need) > 0 ? need : part;
}

/// Divides [need] in proportion to the incomes of [members]: `null` as long as
/// one of them does not show theirs, or when they all are zero.
Map<String, Money>? splitByIncome(Money need, List<SpaceMember> members) {
  final incomes = {
    for (final member in members) member.userId: ?member.income?.cents,
  };
  return incomes.length < members.length ? null : splitNeed(need, incomes);
}
