import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/in_front.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/data/accounts_data_providers.dart';
import 'package:zeni/features/accounts/domain/entities/bank_connection.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/consent_banner.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/budgets/presentation/month_recap.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/presentation/transaction_sheet.dart';

/// The notification [id], that the user has tapped outside the app: the cache
/// may not know it yet. Null when it is gone, or out of reach.
Future<AppNotification?> fetchNotification(
  ProviderContainer container,
  String id,
) async {
  final repository = container.read(notificationsRepositoryProvider);
  final sync = container.read(appSyncProvider.notifier);
  Future<AppNotification?> find() async {
    final inbox = await repository.watchInbox().first;
    return inbox.where((notification) => notification.id == id).firstOrNull;
  }

  return await find() ??
      await sync.join().then((_) => find()) ??
      // The sync that was going on may have started before it was written.
      await sync.join().then((_) => find());
}

/// Shows what [notification] is about, in its space, unless the user leaves
/// the page of [context] meanwhile.
Future<void> openNotification(
  BuildContext context,
  WidgetRef ref,
  AppNotification notification,
) async {
  final spaceId = notification.spaceId;
  final event = notification.event;
  // The page may close while the cache answers.
  final container = ProviderScope.containerOf(context, listen: false);
  Future<bool> find() async => switch (event) {
    LargeExpense(:final transactionId) || NewSubscription(:final transactionId)
        when !await _isCached(container, transactionId) =>
      false,
    _ => spaceId == null || await _showSpace(container, spaceId),
  };
  var found = await find();
  if (!found && container.read(appSyncProvider).running) {
    // It may still be on its way.
    await container.read(appSyncProvider.notifier).join();
    if (!context.mounted || !isInFront(context)) return;
    found = await find();
  }
  if (!context.mounted || !isInFront(context)) return;
  if (!found) return showFailure(context, const NotFoundFailure());

  switch (event) {
    case BudgetReached(:final budgetId, :final month):
      ref.read(budgetMonthOffsetProvider.notifier).show(month);
      await openInTab(context, BudgetDetailRoute(budgetId: budgetId));
    case BankExpiring(:final connectionId):
      final connections = await ref
          .read(accountsRepositoryProvider)
          .watchConnections()
          .first;
      if (!context.mounted || !isInFront(context)) return;
      final connection = connections
          .where((connection) => connection.id == connectionId)
          .firstOrNull;
      final now = ref.read(clockProvider);
      if (connection == null ||
          connection.consentState(now) == ConsentState.valid) {
        // Nothing left to renew.
        const AccountsRoute().go(context);
      } else {
        await renewConsent(context, ref, connection);
      }
    case SpaceChange():
      await const SpaceRoute().push<void>(context);
    case ContributionMissing():
      await const ContributionsRoute().push<void>(context);
    case MonthEnded(:final month):
      showBudgetMonth(context, ref, month);
    case LargeExpense(:final transactionId):
    case NewSubscription(:final transactionId):
      await showTransactionSheet(context, ref, transactionId);
  }
}

/// Whether the transaction [id] is still on the phone: the bank may have
/// taken it back since.
Future<bool> _isCached(ProviderContainer container, String id) async {
  final transactions = await container
      .read(transactionsRepositoryProvider)
      .watchTransactions()
      .first;
  return transactions.any((transaction) => transaction.id == id);
}

/// Shows the space [id]; returns whether the user is still one of its
/// members.
Future<bool> _showSpace(ProviderContainer container, String id) async {
  final spaces = await container
      .read(spacesRepositoryProvider)
      .watchSpaces()
      .first;
  if (!spaces.any((space) => space.id == id)) return false;
  final shown = await container.read(currentSpaceProvider.future);
  if (shown?.id != id) {
    container.read(selectedSpaceIdProvider.notifier).select(id);
    // What follows reads the new space.
    await container.read(currentSpaceProvider.future);
  }
  return true;
}
