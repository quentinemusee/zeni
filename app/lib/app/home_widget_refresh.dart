import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zeni/app/bootstrap.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/app/sync/last_sync.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/mistakes.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/secure_local_storage.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/data/budgets_data_providers.dart';
import 'package:zeni/features/budgets/domain/entities/budget_month.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_reader.dart';
import 'package:zeni/features/home_widget/presentation/widget_amounts.dart';
import 'package:zeni/features/provisions/data/provisions_data_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';

/// Brings news to the widget of the home screen while the app is closed:
/// every few hours, Android starts Dart for nothing else.
Future<void> refreshClosedApp() async {
  final storage = _SessionOfTheApp();
  try {
    await initializeServices(storage);
    final container = ProviderContainer(
      overrides: [
        cacheFileProvider.overrideWithValue(CacheInMemory()),
        // Nor the changes kept on the phone: the app sends them.
        waitingFileProvider.overrideWithValue(WaitingInMemory()),
      ],
      observers: const [MistakeObserver()],
    );
    await bringNews(container);
  } finally {
    await storage.saved;
    await const HomeWidget().done();
  }
}

/// The session as the app left it. When the server closed it, the app finds it
/// again and tells why it asks to sign in.
class _SessionOfTheApp extends SecureLocalStorage {
  @override
  Future<void> removePersistedSession() async {}
}

/// Fetches what the widget shows, and nothing else. Without an answer of the
/// server, it keeps what it has: a page for each day of the month.
///
/// Nobody listens to the providers here, and they would only tell what they
/// read first: everything comes straight from the repositories.
Future<void> bringNews(ProviderContainer container) async {
  final widget = container.read(homeWidgetProvider);
  final flags = container.read(localFlagsProvider);
  final auth = container.read(authRepositoryProvider);
  // Its user may have chosen another language, but it comes with the figures.
  final l10n = translationsIn(null);

  if (auth.currentUserId == null) {
    return await widget.show(homeWidgetMessage(l10n.widgetSignedOut));
  }
  if (!await flags.read(AppLock.offFlag) &&
      !await flags.read(WidgetAmounts.flag)) {
    return await widget.show(homeWidgetMessage(l10n.widgetLocked));
  }
  final failure = await _fetch(container);
  final userId = auth.currentUserId;
  if (userId == null) {
    return await widget.show(homeWidgetMessage(l10n.widgetSignedOut));
  }
  if (failure != null) return;
  final profile = await container
      .read(profileRepositoryProvider)
      .watchProfile(userId)
      .first;
  final translations = translationsIn(localeOf(profile));
  await translations.loadDates();
  final content = await container
      .read(homeWidgetReaderProvider)
      .read(
        translations,
        today: container.read(clockProvider),
        selectedSpaceId: await container
            .read(selectedSpaceStoreProvider)
            .read(),
        amountsHidden: await flags.read(AmountsHidden.flag),
      );
  await widget.show(content);
}

Future<Failure?> _fetch(ProviderContainer container) async {
  final now = container.read(clockProvider);
  // The spaces first: the rest depends on them.
  if (await container.read(syncUserDataProvider)() case Err(:final failure)) {
    return failure;
  }
  final spaces = await container
      .read(spacesRepositoryProvider)
      .watchSpaces()
      .first;
  final budgets = container.read(budgetsRepositoryProvider);
  final provisions = container.read(provisionsRepositoryProvider);
  final results = await Future.wait([
    container.read(transactionsRepositoryProvider).refreshCategories(),
    for (final space in spaces)
      for (final refresh in [budgets.refresh, provisions.refresh])
        refresh(
          space.id,
          BudgetMonth.containing(now, startDay: space.budgetMonthStartDay),
        ),
  ]);
  final failure = results
      .map((result) => result.failureOrNull)
      .nonNulls
      .firstOrNull;
  if (failure == null) await container.read(lastSyncStoreProvider).write(now);
  return failure;
}
