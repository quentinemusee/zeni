import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/lock_gate.dart';
import 'package:zeni/app/router/app_router.dart';
import 'package:zeni/app/router/keyboard_focus.dart';
import 'package:zeni/app/shell/action_progress.dart';
import 'package:zeni/app/sync/app_sync.dart';
import 'package:zeni/app/sync/sync_notice.dart';
import 'package:zeni/app/theme/app_theme.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/core/ui/phone_bars.dart';
import 'package:zeni/core/ui/read_only.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';
import 'package:zeni/features/home_widget/presentation/home_widget_updates.dart';
import 'package:zeni/features/late_changes/domain/entities/waiting_change.dart';
import 'package:zeni/features/late_changes/presentation/late_changes.dart';
import 'package:zeni/features/late_changes/presentation/waiting_providers.dart';
import 'package:zeni/features/notifications/presentation/phone_alerts.dart';

class ZeniApp extends ConsumerWidget {
  const new({super.key});

  static final _keyboardFocus = KeyboardFocus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // They follow the session, whatever shows: the cache opens, closes and is
    // deleted with it, and the alerts come to the phone and the figures to its
    // home screen as long as it lasts.
    ref
      ..listen(appDatabaseProvider, (_, _) {})
      ..listen(lateChangesProvider, (_, _) {})
      ..listen(phoneAlertsProvider, (_, _) {})
      ..listen(homeWidgetUpdatesProvider, (_, _) {});
    final amountsHidden = ref.watch(amountsHiddenProvider);
    final offline = ref.watch(offlineProvider);
    final kept = {
      for (final kind
          in ref.watch(offlineKindsProvider).value ?? const <ChangeKind>{})
        kind.name,
    };
    return MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      locale: ref.watch(appLocaleProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(appRouterProvider),
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        final pages = FocusTraversalGroup(
          policy: _keyboardFocus,
          child: SyncNotice(child: ActionProgress(child: child!)),
        );
        return PhoneBars(
          child: LockGate(
            child: AmountPrivacy(
              hidden: amountsHidden,
              child: ReadOnly(
                active: offline,
                kept: kept,
                onRetry: () =>
                    unawaited(ref.read(appSyncProvider.notifier).refresh()),
                child: AppConfig.isDev
                    ? Banner(
                        message: context.l10n.devBanner,
                        location: BannerLocation.topEnd,
                        child: pages,
                      )
                    : pages,
              ),
            ),
          ),
        );
      },
    );
  }
}
