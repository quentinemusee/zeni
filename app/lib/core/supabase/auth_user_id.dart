import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';

part 'auth_user_id.g.dart';

/// The id of the signed-in user, or `null`.
@Riverpod(keepAlive: true)
class AuthUserId extends _$AuthUserId {
  @override
  String? build() {
    final auth = ref.watch(supabaseClientProvider).auth;
    final changes = auth.onAuthStateChange.listen(
      // Where the session stands now: the stream also tells its whole past.
      (_) => state = auth.currentUser?.id,
      // A token that could not be refreshed: the session is still there.
      onError: (_) {},
    );
    ref.onDispose(changes.cancel);
    return auth.currentUser?.id;
  }
}
