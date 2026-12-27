import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/contributions/domain/entities/contributions.dart';

/// The contributions of the members of a group to their joint account.
abstract interface class ContributionsRepository {
  /// Emits what is known of the contributions of [spaceId]; `null` until it
  /// is fetched, and as long as the server does not know about them.
  Stream<Contributions?> watch(String spaceId);

  /// Fetches the contributions of [spaceId], with what the group plans to pay
  /// in [month], its current one.
  Future<Result<void, Failure>> refresh(String spaceId, BudgetMonth month);

  /// Proposes to the members of [spaceId] that each pays their part of [need]
  /// on [dueDay]. The server computes the parts; the [shares] of the members
  /// only count when they chose them.
  Future<Result<void, Failure>> propose(
    String spaceId, {
    required ContributionMode mode,
    required Money need,
    required int dueDay,
    required Map<String, Money> shares,
  });

  /// Proposes to ask for nothing any more.
  Future<Result<void, Failure>> stop(String spaceId);

  /// Says that [userId] sent a transfer to a joint account, `null` when it is
  /// not a contribution. Those that look the same follow.
  Future<Result<void, Failure>> setSender(String transactionId, String? userId);
}
