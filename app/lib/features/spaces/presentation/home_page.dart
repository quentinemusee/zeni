import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/presentation/budget_overview_section.dart';
import 'package:zeni/features/budgets/presentation/budgets_controller.dart';
import 'package:zeni/features/budgets/presentation/budgets_providers.dart';
import 'package:zeni/features/provisions/presentation/balance_header_card.dart';
import 'package:zeni/features/provisions/presentation/provisions_controller.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';
import 'package:zeni/features/transactions/data/transactions_data_providers.dart';
import 'package:zeni/features/transactions/presentation/transactions_providers.dart';

/// The home screen of the personal space.
class HomePage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  @override
  void initState() {
    super.initState();
    // Fill or refresh the cache each time the home screen opens.
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  Future<void> _sync() async {
    final result = await ref.read(syncUserDataProvider)();
    // The transactions feed the "to sort" counter and the budget names;
    // their failure shows on the transactions screen.
    await ref.read(transactionsRepositoryProvider).refresh();
    // A budget failure shows through the controller's state.
    if (mounted) await ref.read(budgetsControllerProvider.notifier).refresh();
    if (mounted) {
      await ref.read(provisionsControllerProvider.notifier).refresh();
    }
    if (!mounted) return;
    if (result case Err(:final failure)) {
      final l10n = context.l10n;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(l10n.failureMessage(failure)),
            action: SnackBarAction(label: l10n.retry, onPressed: _sync),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final profile = ref.watch(currentProfileProvider).value;
    final space = ref.watch(personalSpaceProvider).value;
    final toSort = ref.watch(uncategorizedCountProvider);

    // Keeps the budget actions alive while the home screen is shown; a
    // network failure already shows through the sync above.
    ref
      ..watch(budgetsControllerProvider)
      ..watch(provisionsControllerProvider);

    // Fetch each month shown (another month, or a new start day).
    ref.listen(shownBudgetMonthProvider, (previous, next) {
      if (next != null && next != previous) {
        unawaited(ref.read(budgetsControllerProvider.notifier).refresh());
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(
          space == null || space.isPersonal
              ? l10n.personalSpaceName
              : space.name ?? l10n.personalSpaceName,
        ),
        actions: [
          IconButton(
            tooltip: l10n.settingsTitle,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => const SettingsRoute().go(context),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _sync,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (profile != null)
              Row(
                children: [
                  CircleAvatar(
                    radius: 28,
                    foregroundImage: profile.avatarUrl == null
                        ? null
                        : NetworkImage(profile.avatarUrl!),
                    child: const Icon(Icons.person_outline),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      l10n.homeGreeting(profile.firstName),
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 24),
            const BalanceHeaderCard(),
            const SizedBox(height: 16),
            const BudgetOverviewSection(),
            const SizedBox(height: 24),
            Card(
              child: ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined),
                title: Text(l10n.accountsTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => const AccountsRoute().go(context),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.receipt_long_outlined),
                title: Text(l10n.transactionsTitle),
                subtitle: toSort == 0
                    ? null
                    : Text(l10n.transactionsToSort(toSort)),
                trailing: toSort == 0
                    ? const Icon(Icons.chevron_right)
                    : Badge(
                        label: Text('$toSort'),
                        child: const Icon(Icons.chevron_right),
                      ),
                onTap: () => const TransactionsRoute().go(context),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.event_repeat_outlined),
                title: Text(l10n.provisionsTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => const ProvisionsRoute().go(context),
              ),
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.pie_chart_outline),
                title: Text(l10n.netWorthTitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => const NetWorthRoute().go(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
