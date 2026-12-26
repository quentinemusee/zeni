import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/app/app.dart';
import 'package:zeni/core/config/app_config.dart';
import 'package:zeni/core/supabase/secure_local_storage.dart';

/// Initializes the services, then starts the app.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    authOptions: FlutterAuthClientOptions(localStorage: SecureLocalStorage()),
    // The screens show the cache meanwhile: better tell soon that nothing
    // comes than insist.
    postgrestOptions: const PostgrestClientOptions(
      retryCount: 1,
      requestTimeout: Duration(seconds: 30),
    ),
  );
  runApp(const ProviderScope(child: ZeniApp()));
}
