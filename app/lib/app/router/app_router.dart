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
    routes: $appRoutes,
    refreshListenable: authChanges,
    redirect: (context, state) => authRedirect(
      signedIn: auth.currentUserId != null,
      location: state.matchedLocation,
    ),
  );

  ref.onDispose(() {
    unawaited(subscription.cancel());
    authChanges.dispose();
    router.dispose();
  });
  return router;
}

/// Where to send a user who opens [location].
String? authRedirect({required bool signedIn, required String location}) {
  final signInLocation = const SignInRoute().location;
  if (!signedIn) return location == signInLocation ? null : signInLocation;
  if (location == signInLocation) return const HomeRoute().location;
  return null;
}
