import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/contributions/domain/entities/contribution_plan.dart';
import 'package:zeni/features/provisions/presentation/provisions_providers.dart';
import 'package:zeni/features/sharing/domain/entities/space_request.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';
import 'package:zeni/features/transactions/domain/entities/category.dart';
import 'package:zeni/features/transactions/presentation/category_labels.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The label of [mode].
String expenseModeLabel(AppLocalizations l10n, SharedExpenseMode mode) =>
    switch (mode) {
      SharedExpenseMode.commonBalanced => l10n.expenseModeBalanced,
      SharedExpenseMode.commonUnbalanced => l10n.expenseModeUnbalanced,
      SharedExpenseMode.ignore => l10n.expenseModeIgnore,
    };

/// The label of [status].
String requestStatusLabel(AppLocalizations l10n, SpaceRequestStatus status) =>
    switch (status) {
      SpaceRequestStatus.pending => l10n.requestPending,
      SpaceRequestStatus.applied => l10n.requestApplied,
      SpaceRequestStatus.rejected => l10n.requestRejected,
      SpaceRequestStatus.cancelled => l10n.requestCancelled,
      SpaceRequestStatus.reverted => l10n.requestReverted,
    };

/// The default split [split] in words; [names] name the members.
String splitText(
  AppLocalizations l10n,
  Map<String, int>? split,
  Map<String, String> names,
) => split == null
    ? l10n.spaceExpenseSplitEqual
    : [
        for (final MapEntry(key: user, value: percent) in split.entries)
          l10n.memberPercent(names[user] ?? l10n.requestFormerMember, percent),
      ].join(', ');

/// What a [request] changes, in words.
class RequestText extends ConsumerWidget {
  /// Creates the text.
  const new({required this.request, super.key});

  /// The request.
  final SpaceRequest request;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Text(describeRequest(context, ref, request));
}

/// What [request] changes, in words, with what the cache knows of it. To call
/// from `build`.
String describeRequest(
  BuildContext context,
  WidgetRef ref,
  SpaceRequest request,
) {
  final members =
      ref.watch(spaceMembersProvider(request.spaceId)).value ?? const [];
  return requestText(
    context.l10n,
    request,
    ref.watch(categoriesByIdProvider),
    names: {for (final m in members) m.userId: m.displayName},
    replaced: _replaced(ref, request),
    money: context.money,
  );
}

/// The amount a waiting [request] would replace: the server only keeps it
/// once the request applies.
Money? _replaced(WidgetRef ref, SpaceRequest request) {
  if (request.status != SpaceRequestStatus.pending) return null;
  final payload = request.payload;
  return switch (request.kind) {
    SpaceRequestKind.budget => switch (ref
        .watch(currentBudgetOverviewProvider)
        .value) {
      final overview? when overview.spaceId == request.spaceId =>
        overview.budgets
            .where((b) => b.categoryId == payload['category_id'])
            .firstOrNull
            ?.amount,
      _ => null,
    },
    SpaceRequestKind.provision =>
      (ref.watch(provisionsProvider).value ?? const [])
          .where((p) => p.id == payload['provision_id'])
          .firstOrNull
          ?.amount,
    _ => null,
  };
}

/// What [request] changes, in words; [categories] name the categories and
/// [names] the members. A request that waits does not know yet the amount it
/// replaces: it is [replaced]. Amounts are written by [money].
String requestText(
  AppLocalizations l10n,
  SpaceRequest request,
  Map<String, Category> categories, {
  Map<String, String> names = const {},
  Money? replaced,
  String Function(Money amount)? money,
}) {
  final format = money ?? l10n.formatMoney;
  final payload = request.payload;
  final previous = request.previous;
  final currency = Currency.fromCode(
    (payload['currency'] ?? previous?['currency'] ?? 'EUR') as String,
  );
  String? amount(Map<String, Object?>? state) {
    final cents = state?['amount_cents'];
    return state == null || state['deleted'] == true || cents == null
        ? null
        : format(Money((cents as num).toInt(), currency));
  }

  String change(String name) {
    if (request.isDeletion) return l10n.requestDelete(name);
    final after = amount(payload) ?? '';
    final before =
        amount(previous) ?? (replaced == null ? null : format(replaced));
    return before == null || before == after
        ? l10n.requestSet(name, after)
        : l10n.requestChange(name, before, after);
  }

  switch (request.kind) {
    case SpaceRequestKind.combinedView:
      return l10n.requestCombinedView;
    case SpaceRequestKind.expenseMode:
      final mode = SharedExpenseMode.values.firstWhere(
        (mode) => _dbName(mode) == payload['mode'],
        orElse: () => SharedExpenseMode.commonBalanced,
      );
      return l10n.requestExpenseMode(expenseModeLabel(l10n, mode));
    case SpaceRequestKind.budget:
      final category = categories[payload['category_id']];
      return change(
        l10n.requestBudget(
          category == null ? l10n.budgetTotal : categoryName(l10n, category),
        ),
      );
    case SpaceRequestKind.provision:
      final name = (payload['name'] ?? previous?['name'] ?? '') as String;
      return change(l10n.requestProvision(name));
    case SpaceRequestKind.expenseSplit:
      final split = payload['split'];
      return l10n.requestExpenseSplit(
        splitText(
          l10n,
          split is Map<String, Object?>
              ? split.map(
                  (user, percent) => MapEntry(user, (percent! as num).toInt()),
                )
              : null,
          names,
        ),
      );
    case SpaceRequestKind.contributionPlan:
      final plan = ContributionPlan.fromState(payload);
      if (plan == null) return l10n.requestNoContributions;
      return l10n.requestContributions(
        format(plan.need),
        plan.dueDay,
        [
          for (final MapEntry(key: user, value: share) in plan.shares.entries)
            l10n.memberAmount(
              names[user] ?? l10n.requestFormerMember,
              format(share),
            ),
        ].join(', '),
      );
    case SpaceRequestKind.mainCurrency:
      return payload['chosen'] == false
          ? l10n.requestMainCurrencyAutomatic(currency.code)
          : l10n.requestMainCurrency(currency.code);
    case SpaceRequestKind.accountMerge:
      return l10n.requestAccountMerge(
        '${payload['account_name'] ?? ''}',
        '${payload['into_name'] ?? ''}',
      );
    case SpaceRequestKind.rule:
      final pattern =
          (payload['pattern'] ?? previous?['pattern'] ?? '') as String;
      if (request.isDeletion) {
        return l10n.requestDelete(l10n.requestRule(pattern));
      }
      final category = categories[payload['category_id']];
      return l10n.requestSet(
        l10n.requestRule(pattern),
        category == null ? '' : categoryName(l10n, category),
      );
  }
}

String _dbName(SharedExpenseMode mode) => switch (mode) {
  SharedExpenseMode.commonBalanced => 'common_balanced',
  SharedExpenseMode.commonUnbalanced => 'common_unbalanced',
  SharedExpenseMode.ignore => 'ignore',
};
