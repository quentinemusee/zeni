import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/app/app.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/mistakes.dart';
import 'package:zeni/core/platform/crash_reports.dart';
import 'package:zeni/core/supabase/secure_local_storage.dart';

/// Initializes the services, then starts the app.
Future<void> bootstrap() async {
  await initializeServices(SecureLocalStorage());
  runZeni();
}

/// Makes ready what the app and the updates of its widget both need, with the
/// session that [storage] keeps.
Future<void> initializeServices(SecureLocalStorage storage) async {
  WidgetsFlutterBinding.ensureInitialized();
  const CrashReports().watch();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: storage,
      // The router hands the links of the mails to their page; left to
      // Supabase, the `code` of a bank return would be tried as a session too.
      detectSessionInUri: false,
    ),
    // The screens show the cache meanwhile: better tell soon that nothing
    // comes than insist.
    postgrestOptions: const PostgrestClientOptions(
      retryCount: 1,
      requestTimeout: Duration(seconds: 30),
    ),
  );
}

/// Shows the app, with [overrides] in place of its services for the demo of
/// the tests.
void runZeni({List<Override> overrides = const []}) {
  // From Android 15 on, the phone does it by itself.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  runApp(
    ProviderScope(
      overrides: overrides,
      observers: const [MistakeObserver()],
      child: const ZeniApp(),
    ),
  );
}
