import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/money/currencies.dart';
import 'package:zeni/core/money/money.dart';
import 'package:zeni/core/ui/choose_one.dart';
import 'package:zeni/core/ui/confirm.dart';
import 'package:zeni/features/accounts/domain/entities/account.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/sharing/presentation/sharing_controller.dart';
import 'package:zeni/features/sharing/presentation/space_page.dart';
import 'package:zeni/features/spaces/domain/entities/space.dart';

/// The main currency of [space], and the way to choose another one. Nothing
/// shows while the server has none to give.
class MainCurrencyTile extends ConsumerWidget {
  /// Creates the tile.
  const new({required this.space, this.leading, super.key});

  /// The space.
  final Space space;

  /// What comes before the title.
  final Widget? leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = space.givenCurrency;
    if (currency == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final busy = ref.watch(sharingControllerProvider).isLoading;
    return ListTile(
      leading: leading,
      title: Text(l10n.mainCurrency),
      subtitle: Text(
        space.mainCurrencyChosen
            ? currency.code
            : l10n.mainCurrencyAutomatic(currency.code),
      ),
      // As the lines around it: those of a group end with a pen.
      trailing: leading == null ? const Icon(Icons.edit_outlined) : null,
      onTap: busy
          ? null
          : () => unawaited(_chooseMainCurrency(context, ref, space)),
    );
  }
}

/// Lets a member choose the main currency of [space], after telling what it
/// changes: nothing is converted.
Future<void> _chooseMainCurrency(
  BuildContext context,
  WidgetRef ref,
  Space space,
) async {
  final l10n = context.l10n;
  final controller = ref.read(sharingControllerProvider.notifier);
  final held = [
    for (final account in ref.read(accountsProvider).value ?? const <Account>[])
      if (account.spaceId == space.id) account.balance.currency,
  ];
  // An empty code stands for the choice left to the accounts.
  const automatic = '';
  final current = space.mainCurrencyChosen
      ? space.mainCurrency.code
      : automatic;
  final code = await chooseOne(
    context,
    title: l10n.mainCurrency,
    options: [
      automatic,
      for (final currency in offeredCurrencies(
        space.mainCurrency,
        others: held,
      ))
        currency.code,
    ],
    current: current,
    label: (code) => code == automatic ? l10n.mainCurrencyFollow : code,
    detail: (code) => code == automatic ? l10n.mainCurrencyFollowHint : null,
  );
  if (code == null || code == current || !context.mounted) return;
  if (!await confirmAction(
    context,
    l10n.mainCurrencyWarning,
    l10n.mainCurrencyChange,
  )) {
    return;
  }
  final done = await controller.setMainCurrency(
    space,
    code == automatic ? null : Currency.fromCode(code),
  );
  if (done && !space.isPersonal && context.mounted) {
    notifyAgreement(context, ref);
  }
}
