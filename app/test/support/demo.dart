import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:zeni/app/bootstrap.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/platform/network.dart';
import 'package:zeni/core/supabase/live_changes.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/auth/data/auth_data_providers.dart';

import 'fake_platform.dart';
import 'fake_supabase.dart';

/// The app on a real phone with the household of the tests: nothing to sign up
/// for, nothing to break, and everything the phone does for real, the encrypted
/// cache, the lock, the network and the notifications.
///
/// `flutter run --flavor dev --dart-define-from-file=config/dev.json
/// -t test/support/demo.dart`
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const CrashReports().watch();
  final server = FakeSupabase(today: DateUtils.dateOnly(DateTime.now()))
    ..latency = const Duration(milliseconds: 300);
  await server.client.auth.setInitialSession(FakeSupabase.session());
  // The fake server is in the phone: it has to be told when it is out of reach.
  final network = Network();
  network.changes().listen((connected) => server.offline = !connected);
  runZeni(
    overrides: [
      supabaseClientProvider.overrideWithValue(server.client),
      googleIdTokenSourceProvider.overrideWithValue(FakeGoogle()),
      networkProvider.overrideWithValue(network),
      liveChangesProvider.overrideWithValue(FakeRealtime()),
    ],
  );
}
