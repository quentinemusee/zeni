import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/app/router/orphan_sheets.dart';
import 'package:zeni/app/router/routes.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/auth/domain/entities/auth_link.dart';

part 'app_router.g.dart';

/// The app router: signed-out users only reach the sign-in screen.
@Riverpod(keepAlive: true)
GoRouter appRouter(Ref ref) {
  final user = ValueNotifier(ref.read(authUserIdProvider));
  ref.listen(authUserIdProvider, (_, userId) => user.value = userId);

  final router = GoRouter(
    navigatorKey: rootNavigatorKey,
    observers: [OrphanSheets()],
    routes: $appRoutes,
    refreshListenable: user,
    redirect: (context, state) =>
        authRedirect(signedIn: user.value != null, uri: state.uri),
  );

  ref.onDispose(() {
    router.dispose();
    user.dispose();
  });
  return router;
}

/// Where to send a user who opens [uri]: through the sign-in screen when
/// signed out, then to the link that opened the app, if one did.
String? authRedirect({required bool signedIn, required Uri uri}) {
  // The link or the code of a mail opens its own session, or tells why it
  // cannot.
  if (_isAuthLink(uri.path)) return null;
  final signingIn = const {'/sign-in', '/sign-in/email'}.contains(uri.path);
  if (signedIn == !signingIn) return null;
  if (signedIn) {
    final from = Uri.tryParse(uri.queryParameters['from'] ?? '');
    return from != null && _isLink(from) ? '$from' : const HomeRoute().location;
  }
  // An App Link comes with its host.
  final here = Uri(path: uri.path, query: uri.hasQuery ? uri.query : null);
  return SignInRoute(from: _isLink(here) ? '$here' : null).location;
}

/// Whether [path] is where the link of a mail arrives, or where its code is
/// typed, signed in or not: the password is chosen there once signed in.
bool _isAuthLink(String path) => {
  const MailCodeRoute().location,
  for (final link in AuthLink.values)
    for (final dev in [false, true]) link.path(dev: dev),
}.contains(path);

/// Whether [uri] is one of the App Links: signing in must not lose them.
bool _isLink(Uri uri) =>
    !uri.hasAuthority &&
    {
      const InviteRoute().location,
      const DevInviteRoute().location,
      const BankReturnRoute().location,
      const DevBankReturnRoute().location,
    }.contains(uri.path);
