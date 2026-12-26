import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/router/app_router.dart';
import 'package:zeni/app/theme/app_theme.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/ui/amount_privacy.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

class ZeniApp extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Opened, closed and deleted with the session, whatever shows.
    ref.listen(appDatabaseProvider, (_, _) {});
    return MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      locale: ref.watch(appLocaleProvider),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(appRouterProvider),
      debugShowCheckedModeBanner: false,
      builder: (context, child) => AmountPrivacy(
        hidden: ref.watch(amountsHiddenProvider),
        child: AppConfig.isDev
            ? Banner(
                message: context.l10n.devBanner,
                location: BannerLocation.topEnd,
                child: child,
              )
            : child!,
      ),
    );
  }
}
