import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/app/lock/lock_tile.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/app_version.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/platform/external_links.dart';
import 'package:zeni/core/ui/ask_text.dart';
import 'package:zeni/core/ui/choose_one.dart';
import 'package:zeni/core/ui/page_margin.dart';
import 'package:zeni/core/ui/sections.dart';
import 'package:zeni/features/accounts/presentation/failure_snack_bar.dart';
import 'package:zeni/features/auth/domain/entities/app_language.dart';
import 'package:zeni/features/auth/domain/usecases/change_name.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/budgets/presentation/month_start.dart';
import 'package:zeni/features/contributions/presentation/income_sheet.dart';
import 'package:zeni/features/files/presentation/export_data.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_tiles.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_updates.dart';
import 'package:zeni/features/notifications/presentation/notifications_providers.dart';
import 'package:zeni/features/settings/presentation/crash_report_tiles.dart';
import 'package:zeni/features/settings/presentation/crash_reporting.dart';
import 'package:zeni/features/settings/presentation/settings_controller.dart';
import 'package:zeni/features/sharing/presentation/main_currency.dart';
import 'package:zeni/features/sharing/presentation/member_avatar.dart';
import 'package:zeni/features/spaces/presentation/spaces_providers.dart';

/// Who the user is, how they like the app, and their account.
class SettingsPage extends ConsumerWidget {
  /// Creates the page.
  const new({super.key});

  Future<void> _chooseLanguage(
    BuildContext context,
    SettingsController controller,
    AppLanguage current,
  ) async {
    final l10n = context.l10n;
    final language = await chooseOne(
      context,
      title: l10n.settingsLanguage,
      options: AppLanguage.values,
      current: current,
      label: (language) => _languageLabel(l10n, language),
    );
    if (language != null) await controller.changeLanguage(language);
  }

  /// Signs out; asks first when changes made without a connection would be
  /// lost with the session.
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final controller = ref.read(settingsControllerProvider.notifier);
    // What it offers to take back would be gone.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final unsaved = await controller.unsavedBeforeSignOut();
    if (unsaved > 0) {
      if (!context.mounted) return;
      final leaves = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          content: Text(l10n.signOutWaitingBody(unsaved)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(l10n.signOut),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(l10n.signOutStay),
            ),
          ],
        ),
      );
      if (!(leaves ?? false)) return;
    }
    await controller.signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final profile = ref.watch(currentProfileProvider).value;
    final language = profile?.language ?? AppLanguage.system;
    final personal = ref.watch(personalSpaceProvider).value;
    final hasGroup = (ref.watch(spacesProvider).value ?? const []).any(
      (space) => !space.isPersonal,
    );
    final version = ref.watch(appVersionProvider).value;
    final crashReports = ref.watch(crashReportingProvider).value;
    final hasWidget = ref.watch(homeWidgetUpdatesProvider).value ?? false;
    final busy = ref.watch(settingsControllerProvider).isLoading;
    final controller = ref.read(settingsControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          16,
          8,
          16,
          32,
        ).aboveNavigationBar(context),
        children: [
          const _Profile(),
          SectionHeader(title: l10n.settingsPreferences),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.translate),
                  title: Text(l10n.settingsLanguage),
                  subtitle: Text(_languageLabel(l10n, language)),
                  enabled: !busy,
                  onTap: () =>
                      unawaited(_chooseLanguage(context, controller, language)),
                ),
                if (personal != null)
                  ListTile(
                    leading: const Icon(Icons.event_repeat_outlined),
                    title: Text(l10n.settingsMonthStart),
                    subtitle: Text(
                      l10n.settingsMonthStartDay(personal.budgetMonthStartDay),
                    ),
                    onTap: () =>
                        unawaited(chooseMonthStart(context, ref, personal)),
                  ),
                if (personal != null)
                  MainCurrencyTile(
                    space: personal,
                    leading: const Icon(Icons.currency_exchange),
                  ),
                // It only serves a group.
                if (profile != null && (hasGroup || profile.income != null))
                  ListTile(
                    leading: const Icon(Icons.payments_outlined),
                    title: Text(l10n.incomeLabel),
                    subtitle: Text(
                      incomeText(
                        context,
                        income: profile.income,
                        isShown: profile.showsIncome,
                      ),
                    ),
                    onTap: () => unawaited(showIncomeSheet(context)),
                  ),
                // The server may not have told anything about alerts yet.
                if (ref.watch(
                  alertSettingsProvider.select(
                    (alerts) => alerts.value != null,
                  ),
                ))
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: Text(l10n.alertsTitle),
                    subtitle: Text(l10n.alertsHint),
                    onTap: () =>
                        unawaited(const AlertsRoute().push<void>(context)),
                  ),
                ListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: Text(l10n.categoriesTitle),
                  subtitle: Text(l10n.categoriesHint),
                  onTap: () =>
                      unawaited(const CategoriesRoute().push<void>(context)),
                ),
                const HomeWidgetTile(),
              ],
            ),
          ),
          SectionHeader(title: l10n.settingsSecurity),
          Card(
            child: Column(
              children: [
                const LockTile(),
                if (hasWidget && ref.watch(appLockProvider) != LockStatus.off)
                  const WidgetAmountsTile(),
              ],
            ),
          ),
          SectionHeader(title: l10n.settingsAccount),
          Card(
            child: Column(
              children: [
                const ExportTile(),
                if (ref.watch(hasPasswordProvider))
                  ListTile(
                    leading: const Icon(Icons.password),
                    title: Text(l10n.changePassword),
                    onTap: () => unawaited(
                      openForm(context, const ChangePasswordRoute()),
                    ),
                  ),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: Text(l10n.signOut),
                  enabled: !busy,
                  onTap: () => unawaited(_signOut(context, ref)),
                ),
                ListTile(
                  leading: const Icon(Icons.delete_forever_outlined),
                  title: Text(l10n.deleteAccount),
                  iconColor: scheme.error,
                  textColor: scheme.error,
                  onTap: () =>
                      unawaited(const DeleteAccountRoute().push<void>(context)),
                ),
              ],
            ),
          ),
          SectionHeader(title: l10n.settingsAbout),
          Card(
            child: Column(
              children: [
                _WebPage(
                  icon: Icons.shield_outlined,
                  title: l10n.settingsPrivacy,
                  page: AppConfig.privacyPage,
                ),
                _WebPage(
                  icon: Icons.description_outlined,
                  title: l10n.settingsTerms,
                  page: AppConfig.termsPage,
                ),
                if (crashReports != null &&
                    crashReports != CrashReportStatus.unavailable)
                  const CrashReportsTile(),
                ListTile(
                  leading: const Icon(Icons.favorite_outline),
                  title: Text(l10n.settingsLicenses),
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: l10n.appTitle,
                    applicationVersion: version,
                  ),
                ),
              ],
            ),
          ),
          if (version != null)
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Text(
                l10n.settingsVersion(version),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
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

/// Who is signed in, and with which account.
class _Profile extends ConsumerWidget {
  const new();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final profile = ref.watch(currentProfileProvider).value;
    final email = ref.watch(currentEmailProvider);
    if (profile == null) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        leading: MemberAvatar(
          name: profile.displayName,
          avatarUrl: profile.avatarUrl,
          radius: 24,
        ),
        title: Text(profile.displayName),
        subtitle: email == null ? null : Text(email),
        trailing: Icon(
          Icons.edit_outlined,
          semanticLabel: l10n.settingsEditName,
        ),
        onTap: () async {
          final controller = ref.read(settingsControllerProvider.notifier);
          final name = await askText(
            context,
            title: l10n.settingsName,
            label: l10n.settingsNameHint,
            initial: profile.displayName,
            maxLength: ChangeName.maxLength,
          );
          if (name == null || name == profile.displayName) return;
          await controller.changeName(name);
        },
      ),
    );
  }
}

/// Opens a page of the website of Zeni.
class _WebPage extends ConsumerWidget {
  const new({required this.icon, required this.title, required this.page});

  final IconData icon;
  final String title;
  final Uri page;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    trailing: const Icon(Icons.open_in_new, size: 18),
    onTap: () async {
      final opening = await ref
          .read(externalLinksProvider)
          .open(page, inBrowser: true);
      if (opening is LinkNotOpened && context.mounted) {
        showMessage(context, context.l10n.settingsPageNotOpened);
      }
    },
  );
}
