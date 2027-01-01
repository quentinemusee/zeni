import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/lock/lock_gate.dart';
import 'package:zeni/core/l10n/l10n.dart';
import 'package:zeni/core/platform/device_auth.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/auth_user_id.dart';
import 'package:zeni/features/auth/presentation/auth_providers.dart';

import '../../support/fake_platform.dart';

/// A phone that takes its time to tell what it remembers.
class _SlowFlags extends MemoryFlags {
  final answer = Completer<bool>();

  @override
  Future<bool> read(String key) => answer.future;
}

void main() {
  for (final locks in [true, false]) {
    testWidgets('the launch image stays until the first page is known, with '
        '${locks ? 'a' : 'no'} lock', (tester) async {
      final flags = _SlowFlags();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authUserIdProvider.overrideWithBuild((_, _) => 'camille'),
            translationsProvider.overrideWithValue(
              lookupAppLocalizations(const Locale('en')),
            ),
            localFlagsProvider.overrideWithValue(flags),
            deviceAuthProvider.overrideWithValue(
              FakeDeviceAuth()..answer = DeviceAuthResult.refused,
            ),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: LockGate(child: Text('The accounts')),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(tester.binding.sendFramesToEngine, isFalse);

      // The flag tells that the lock was turned off.
      flags.answer.complete(!locks);
      await tester.pumpAndSettle();
      expect(find.text('Unlock'), locks ? findsOne : findsNothing);
      expect(find.text('The accounts'), locks ? findsNothing : findsOne);
      expect(tester.binding.sendFramesToEngine, isTrue);
    });
  }
}
