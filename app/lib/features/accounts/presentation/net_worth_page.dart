import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/features/accounts/domain/entities/account_kind.dart';
import 'package:zeni/features/accounts/presentation/account_kind_labels.dart';
import 'package:zeni/features/accounts/presentation/accounts_controller.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/accounts/presentation/balance_amount.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';

/// Net worth: current accounts, savings and investments, totals computed by
/// the server.
class NetWorthPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<NetWorthPage> createState() => _NetWorthPageState();
}

class _NetWorthPageState extends ConsumerState<NetWorthPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(ref.read(accountsControllerProvider.notifier).refresh()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final netWorth = ref.watch(netWorthProvider).value;

    ref.listen(accountsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        showFailure(context, error);
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.netWorthTitle)),
      body: RefreshIndicator(
        onRefresh: ref.read(accountsControllerProvider.notifier).refresh,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (netWorth == null || netWorth.isEmpty)
              Text(
                l10n.netWorthEmpty,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge,
              )
            else ...[
              Text(l10n.total, style: theme.textTheme.titleMedium),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: BalanceAmount(
                  balance: netWorth.total,
                  expected: netWorth.expectedTotal,
                  style: theme.textTheme.displaySmall,
                ),
              ),
              const SizedBox(height: 24),
              for (final kind in AccountKind.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(kind.icon),
                  title: Text(kind.groupLabel(l10n)),
                  trailing: BalanceAmount(
                    balance:
                        netWorth.line(kind)?.balance ??
                        const Money.zero(Currency.eur),
                    expected: netWorth.line(kind)?.expectedBalance,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              const SizedBox(height: 24),
              Text(l10n.netWorthBudgetNote, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
