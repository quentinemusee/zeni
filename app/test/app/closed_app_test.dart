import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zeni/app/home_widget_refresh.dart';
import 'package:zeni/app/lock/app_lock.dart';
import 'package:zeni/core/database/cache_file.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/platform/home_widget.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/accounts/presentation/accounts_providers.dart';
import 'package:zeni/features/spaces/data/spaces_data_providers.dart';

import '../support/demo_household.dart';
import '../support/fake_platform.dart';
import '../support/fake_supabase.dart';

/// Dart as Android starts it for the widget, and nothing before.
///
/// Alone in its file: the pages that another test builds load what the app
/// misses when it has none.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('an app without any page brings news to the widget', () async {
    binding.platformDispatcher.localesTestValue = [const Locale('fr')];
    addTearDown(binding.platformDispatcher.clearAllTestValues);
    final server = FakeSupabase();
    await server.client.auth.setInitialSession(FakeSupabase.session());
    final widget = FakeHomeWidget()..place();
    final container = ProviderContainer(
      overrides: [
        supabaseClientProvider.overrideWithValue(server.client),
        cacheFileProvider.overrideWithValue(CacheInMemory()),
        waitingFileProvider.overrideWithValue(WaitingInMemory()),
        clockProvider.overrideWith((ref) => DateTime(2026, 12, 16, 10)),
        selectedSpaceStoreProvider.overrideWithValue(MemorySpaceStore()),
        // Its owner turned the lock off.
        localFlagsProvider.overrideWithValue(
          MemoryFlags()..values[AppLock.offFlag] = true,
        ),
        homeWidgetProvider.overrideWithValue(widget),
      ],
    );
    addTearDown(container.dispose);

    await bringNews(container);

    expect(widget.space, DemoHousehold.meSpace);
    expect(
      widget.page(DateTime(2026, 12, 17))['label'],
      'Disponible au 16 déc.',
    );
  });
}
