import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';

part 'widget_amounts.g.dart';

/// Whether the widget of the home screen shows its amounts although the app
/// locks.
enum WidgetAmountsChoice {
  /// The answer is still being read.
  unknown,

  /// The user was not asked yet, or signed in since: it hides them.
  none,

  /// It hides them.
  hidden,

  /// It shows them, to whoever looks at the home screen.
  shown,
}

/// Remembers, for the user signed in, whether the widget shows its amounts
/// although the app locks.
@Riverpod(keepAlive: true)
class WidgetAmounts extends _$WidgetAmounts {
  /// The name of their agreement among the local flags.
  static const flag = 'widget_amounts_shown';

  static const _answered = 'widget_amounts_answered';

  @override
  WidgetAmountsChoice build() {
    // Each user answers for themselves.
    ref.listen(authUserIdProvider, (_, userId) {
      if (userId == null) unawaited(_write(WidgetAmountsChoice.none));
    });
    unawaited(_restore());
    return WidgetAmountsChoice.unknown;
  }

  /// Keeps the answer of the user.
  Future<void> choose({required bool show}) =>
      _write(show ? WidgetAmountsChoice.shown : WidgetAmountsChoice.hidden);

  Future<void> _restore() async {
    final flags = ref.read(localFlagsProvider);
    final (shown, answered) = await (
      flags.read(flag),
      flags.read(_answered),
    ).wait;
    if (!ref.mounted || state != WidgetAmountsChoice.unknown) return;
    state = shown
        ? WidgetAmountsChoice.shown
        : answered
        ? WidgetAmountsChoice.hidden
        : WidgetAmountsChoice.none;
  }

  Future<void> _write(WidgetAmountsChoice choice) async {
    state = choice;
    final flags = ref.read(localFlagsProvider);
    await flags.write(flag, value: choice == WidgetAmountsChoice.shown);
    await flags.write(_answered, value: choice != WidgetAmountsChoice.none);
  }
}
