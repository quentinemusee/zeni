import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/lock_tile.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/result/failure.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/presentation/budget_month_start_tile.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/settings/presentation/settings_controller.dart';

class SettingsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final language =
        ref.watch(currentProfileProvider).value?.language ?? AppLanguage.system;
    final busy = ref.watch(settingsControllerProvider).isLoading;
    final controller = ref.read(settingsControllerProvider.notifier);

    ref.listen(settingsControllerProvider, (_, next) {
      if (next case AsyncError(:final Failure error)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.failureMessage(error))));
      }
    });

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              l10n.settingsLanguage,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          RadioGroup<AppLanguage>(
            groupValue: language,
            onChanged: (value) {
              if (value == null || busy || ReadOnly.refuses(context)) return;
              unawaited(controller.changeLanguage(value));
            },
            child: Column(
              children: [
                for (final option in AppLanguage.values)
                  RadioListTile<AppLanguage>(
                    value: option,
                    title: Text(_languageLabel(l10n, option)),
                  ),
              ],
            ),
          ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              l10n.settingsBudget,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          const BudgetMonthStartTile(),
          // The server may not have told anything about alerts yet.
          if (ref.watch(
            alertSettingsProvider.select((settings) => settings.value != null),
          ))
            ListTile(
              title: Text(l10n.alertsTitle),
              subtitle: Text(l10n.alertsHint),
              onTap: () => unawaited(const AlertsRoute().push<void>(context)),
            ),
          const Divider(height: 32),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              l10n.settingsSecurity,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          const LockTile(),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(l10n.signOut),
            enabled: !busy,
            onTap: controller.signOut,
          ),
        ],
      ),
    );
  }

  static String _languageLabel(AppLocalizations l10n, AppLanguage language) =>
      switch (language) {
        AppLanguage.system => l10n.languageSystem,
        AppLanguage.french => l10n.languageFrench,
        AppLanguage.english => l10n.languageEnglish,
      };
}
