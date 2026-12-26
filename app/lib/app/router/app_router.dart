import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';

part 'app_router.g.dart';

/// The app router: signed-out users only reach the sign-in screen.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final auth = ref.watch(authRepositoryProvider);
  final authChanges = ValueNotifier<String?>(auth.currentUserId);
  final subscription = auth.watchUserId().listen(
    (userId) => authChanges.value = userId,
  );

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    routes: $appRoutes,
    refreshListenable: authChanges,
    redirect: (context, state) =>
        authRedirect(signedIn: auth.currentUserId != null, uri: state.uri),
  );

  ref.onDispose(() {
    unawaited(subscription.cancel());
    authChanges.dispose();
    router.dispose();
  });
  return router;
}

/// Where to send a user who opens [uri]: through the sign-in screen when
/// signed out, then to the link that opened the app, if one did.
String? authRedirect({required bool signedIn, required Uri uri}) {
  final signingIn = uri.path == const SignInRoute().location;
  if (signedIn == !signingIn) return null;
  if (signedIn) {
    final from = Uri.tryParse(uri.queryParameters['from'] ?? '');
    return from != null && _isLink(from) ? '$from' : const HomeRoute().location;
  }
  // An App Link comes with its host.
  final here = Uri(path: uri.path, query: uri.hasQuery ? uri.query : null);
  return SignInRoute(from: _isLink(here) ? '$here' : null).location;
}

/// Whether [uri] is one of the App Links: signing in must not lose them.
bool _isLink(Uri uri) =>
    !uri.hasAuthority &&
    {
      const InviteRoute().location,
      const DevInviteRoute().location,
      const BankReturnRoute().location,
      const DevBankReturnRoute().location,
    }.contains(uri.path);
