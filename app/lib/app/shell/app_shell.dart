import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/app/shell/action_failures.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/totals_refresher.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/documents.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/platform/pushes.dart';
import 'package:zeni/core/supabase/live_changes.dart';
import 'package:zeni/core/ui/phone_bars.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/home_widget/presentation/widget_amounts.dart';
import 'package:zeni/features/sharing/presentation/sharing_providers.dart';
import 'package:zeni/features/spaces/presentation/show_space.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// The four tabs above their navigation bar; keeps the cache fresh as long
/// as the user is signed in.
class AppShell extends ConsumerStatefulWidget {
  /// Creates the shell around the tabs.
  const new({required this.navigationShell, super.key});

  /// The tabs, each with its own navigator.
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  /// Changes come in bunches: one sync, once they are all there, is enough.
  static const _bunch = Duration(seconds: 1);

  late final StreamSubscription<bool> _network;
  late final StreamSubscription<void> _live;
  late final StreamSubscription<String> _taps;
  late final StreamSubscription<WidgetTap> _widgetTaps;
  late final StreamSubscription<PickedDocument> _files;
  Timer? _soon;

  @override
  void initState() {
    super.initState();
    _network = ref
        .read(networkProvider)
        .changes()
        .listen((connected) => _onNetwork(connected: connected));
    _live = ref.read(liveChangesProvider).changes().listen((_) {
      _soon?.cancel();
      _soon = Timer(_bunch, _sync);
    });
    _taps = ref.read(pushesProvider).opened().listen(_open);
    _widgetTaps = ref
        .read(homeWidgetProvider)
        .opened()
        .listen((tap) => unawaited(_openFromWidget(tap)));
    _files = ref.read(documentsProvider).opened().listen(_openFile);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _soon?.cancel();
    unawaited(_files.cancel());
    unawaited(_widgetTaps.cancel());
    unawaited(_taps.cancel());
    unawaited(_live.cancel());
    unawaited(_network.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(appSyncProvider.notifier).catchUp());
    }
  }

  /// Catches up when the network is back, and tells when it is gone.
  void _onNetwork({required bool connected}) {
    final sync = ref.read(appSyncProvider);
    final missedNothing = sync.failure == null && !sync.running;
    if (!connected || !missedNothing) _sync();
  }

  void _sync() => unawaited(ref.read(appSyncProvider.notifier).refresh());

  /// Opens the notification [id], tapped outside the app.
  void _open(String id) {
    _closeSheets();
    ActivityRoute(open: id).go(context);
  }

  /// Shows what the widget of the home screen showed where the user tapped.
  Future<void> _openFromWidget(WidgetTap tap) async {
    _closeSheets();
    const HomeRoute().go(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final WidgetTap(:spaceId, :budgetId) = tap;
    // A widget that hides its amounts leads here: the way out is asked.
    if (budgetId == null) unawaited(_offerWidgetAmounts());
    if (spaceId == null || !await showSpace(container, spaceId)) return;
    if (budgetId == null || !mounted) return;
    // The page follows the month of the budget tab.
    ref.read(budgetMonthOffsetProvider.notifier).reset();
    await openInTab(context, BudgetDetailRoute(budgetId: budgetId));
  }

  /// Asks whether the widget may show its amounts although the app locks:
  /// touching it while it hides them is the only thing it can do.
  Future<void> _offerWidgetAmounts() async {
    bool hides() =>
        ref.read(appLockProvider) != LockStatus.off &&
        ref.read(widgetAmountsProvider) != WidgetAmountsChoice.shown &&
        ref.read(widgetAmountsProvider) != WidgetAmountsChoice.unknown;
    if (!hides()) return;
    // Once the owner of the phone has answered the lock.
    if (!ref.read(appLockProvider).showsPages) {
      final open = Completer<void>();
      final lock = ref.listenManual(appLockProvider, (_, status) {
        if (status.showsPages && !open.isCompleted) open.complete();
      });
      await open.future;
      lock.close();
    }
    if (!mounted || !hides()) return;
    final l10n = context.l10n;
    final show = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.widgetOffer),
        content: Text(l10n.widgetOfferText),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.widgetOfferShow),
          ),
        ],
      ),
    );
    if (show ?? false) {
      await ref.read(widgetAmountsProvider.notifier).choose(show: true);
    }
  }

  /// Asks which account is the one of [file], that another app opens with
  /// Zeni.
  void _openFile(PickedDocument file) {
    _closeSheets();
    unawaited(openForm(context, ImportFileRoute($extra: file)));
  }

  /// A sheet or a dialog would stay above what the app opens by itself.
  void _closeSheets() => rootNavigatorKey.currentState?.popUntil(
    (route) => route.settings is Page,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final shell = widget.navigationShell;
    final space = ref.watch(currentSpaceProvider).value;

    // Known on every page: who is in the space tells whether a change waits
    // for the others.
    if (space != null && !space.isPersonal) {
      ref.listen(spaceMembersProvider(space.id), (_, _) {});
    }

    // Fetches the figures of each space the user goes to, and of each month
    // the budget tab shows; the sync takes care of the first ones.
    ref
      ..listen(currentSpaceProvider.select((space) => space.value?.id), (
        previous,
        next,
      ) {
        if (previous != null && next != null && next != previous) {
          unawaited(ref.read(totalsRefresherProvider.notifier).now());
        }
      })
      ..listen(shownBudgetMonthProvider, (previous, next) {
        if (previous != null && next != null && next != previous) {
          unawaited(ref.read(budgetsControllerProvider.notifier).refresh());
        }
      })
      ..listen(appSyncProvider.select((sync) => sync.bankFailure), (
        _,
        failure,
      ) {
        if (failure != null) showFailure(context, failure);
      });

    return PopScope(
      // Back returns to the first tab before it leaves the app.
      canPop: shell.currentIndex == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) shell.goBranch(0);
      },
      child: ActionFailures(
        child: Scaffold(
          body: shell,
          bottomNavigationBar: PhoneBars(
            behindButtons: Theme.of(context).colorScheme.surfaceContainer,
            // Larger letters would cut "Transactions" in two on a small phone.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: NavigationBar(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: (index) => shell.goBranch(
                  index,
                  // Tapping the tab one is on goes back to its first page.
                  initialLocation: index == shell.currentIndex,
                ),
                destinations: [
                  NavigationDestination(
                    icon: const Icon(Icons.home_outlined),
                    selectedIcon: const Icon(Icons.home),
                    label: l10n.tabHome,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.account_balance_wallet_outlined),
                    selectedIcon: const Icon(Icons.account_balance_wallet),
                    label: l10n.accountsTitle,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.receipt_long_outlined),
                    selectedIcon: const Icon(Icons.receipt_long),
                    label: l10n.transactionsTitle,
                  ),
                  NavigationDestination(
                    icon: const Icon(Icons.donut_large_outlined),
                    selectedIcon: const Icon(Icons.donut_large),
                    label: l10n.budgetTitle,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
