import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/provisions/domain/entities/balance_header.dart';
import 'package:zeni/features/provisions/domain/entities/due_date.dart';
import 'package:zeni/features/provisions/domain/entities/ignored_series.dart';
import 'package:zeni/features/provisions/domain/entities/provision.dart';
import 'package:zeni/features/provisions/domain/entities/recurring_series.dart';

/// Provisions, recurring series and the balance header, computed by the
/// server.
abstract interface class ProvisionsRepository {
  /// The cached provisions of [spaceId], by name.
  Stream<List<Provision>> watchProvisions(String spaceId);

  /// The cached recurring series of [spaceId], largest first.
  Stream<List<RecurringSeries>> watchRecurring(String spaceId);

  /// What the members of [spaceId] stopped expecting, the latest first.
  Stream<List<IgnoredSeries>> watchIgnored(String spaceId);

  /// The cached balance header of [spaceId], one per currency.
  Stream<List<BalanceHeader>> watchHeader(String spaceId);

  /// The provision each linked transaction of [spaceId] pays, by
  /// transaction id.
  Stream<Map<String, String>> watchLinks(String spaceId);

  /// Fetches everything of [spaceId], the provisions as of [month].
  Future<Result<void, Failure>> refresh(String spaceId, BudgetMonth month);

  /// Creates a provision when [provisionId] is null, else updates it; a
  /// [sourceTransactionId] gives its signature and pays the occurrence it
  /// falls on.
  Future<Result<void, Failure>> saveProvision({
    required String spaceId,
    required String name,
    required Money amount,
    required String? categoryId,
    required List<DueDate> dueDates,
    String? sourceTransactionId,
    String? provisionId,
  });

  /// Deletes a provision.
  Future<Result<void, Failure>> deleteProvision(String provisionId);

  /// Stops expecting [series] in [spaceId]: it leaves the cache at once.
  Future<Result<void, Failure>> ignoreSeries(
    String spaceId,
    RecurringSeries series,
  );

  /// Expects [series] again in [spaceId], from the next [refresh] on.
  Future<Result<void, Failure>> restoreSeries(
    String spaceId,
    IgnoredSeries series,
  );

  /// Links [transactionId] to [provisionId].
  Future<Result<void, Failure>> link(String transactionId, String provisionId);

  /// Unlinks [transactionId] from its provision.
  Future<Result<void, Failure>> unlink(String transactionId);
}
