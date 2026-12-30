import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/notifications/data/notifications_data_providers.dart';
import 'package:zeni/features/notifications/domain/entities/alert_settings.dart';
import 'package:zeni/features/notifications/domain/entities/app_notification.dart';
import 'package:zeni/features/notifications/domain/usecases/large_expenses.dart';
import 'package:zeni/features/notifications/domain/usecases/without_old_reminders.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/domain/entities/account_transaction.dart';
import 'package:zeni/features/transactions/domain/entities/spending_rules.dart';
import 'package:zeni/features/transactions/presentation/spending_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

part 'notifications_providers.g.dart';

/// What the server noticed lately, newest first.
@riverpod
Stream<List<AppNotification>> inbox(Ref ref) => ref
    .watch(notificationsRepositoryProvider)
    .watchInbox()
    .map(withoutOldReminders);

/// How many notifications the user has not seen yet.
@riverpod
int unreadCount(Ref ref) =>
    [...?ref.watch(inboxProvider).value]
        .where((notification) => !notification.isRead)
        .length;

/// What the user wants to be told; null until the server says it.
@riverpod
Stream<AlertSettings?> alertSettings(Ref ref) =>
    ref.watch(notificationsRepositoryProvider).watchSettings();

/// Every cached transaction, whichever space shows it.
@riverpod
Stream<List<AccountTransaction>> everyTransaction(Ref ref) =>
    ref.watch(transactionsRepositoryProvider).watchTransactions();

/// The recent expenses, to see what a limit would have told. As on the
/// server, they count whichever space they are paid from.
@riverpod
LargeExpenses largeExpenses(Ref ref) {
  final accounts = {
    for (final account in [...?ref.watch(cachedAccountsProvider).value])
      account.id: account,
  };
  final categories = ref.watch(categoriesByIdProvider);
  final splits = ref.watch(transactionPartsProvider).value ?? const {};
  final rules = <String, SpendingRules>{};
  int spent(AccountTransaction transaction, String spaceId) =>
      (rules[spaceId] ??= SpendingRules(
        spaceId: spaceId,
        categories: categories,
        splits: splits,
      )).spentCents(transaction);

  return LargeExpenses.of(
    ref.watch(everyTransactionProvider).value ?? const [],
    today: ref.watch(clockProvider),
    currency: ref.watch(mainCurrencyProvider),
    isExpense: (transaction) {
      final account = accounts[transaction.accountId];
      final sharedWith = transaction.sharedSpaceId;
      return account != null &&
          (account.kind == AccountKind.checking &&
                  spent(transaction, transaction.spaceId) > 0 ||
              sharedWith != null && spent(transaction, sharedWith) > 0);
    },
  );
}
