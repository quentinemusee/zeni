import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/result.dart';
import 'package:zeni/features/accounts/presentation/bank_sync_blur.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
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
    // The transactions feed the "to sort" counter; their failure shows on
    // the transactions screen.
    await ref.read(transactionsRepositoryProvider).refresh();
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
            const SizedBox(height: 32),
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
                    : BankSyncBlur(
                        child: Text(l10n.transactionsToSort(toSort)),
                      ),
                trailing: toSort == 0
                    ? const Icon(Icons.chevron_right)
                    : Badge(
                        label: BankSyncBlur(child: Text('$toSort')),
                        child: const Icon(Icons.chevron_right),
                      ),
                onTap: () => const TransactionsRoute().go(context),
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
            const SizedBox(height: 24),
            Text(
              l10n.homeEmptyState,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
