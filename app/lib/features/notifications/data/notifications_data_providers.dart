import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/app_database.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/late_changes/data/late_changes_data_providers.dart';
import 'package:zeni/features/notifications/data/drift_notifications_repository.dart';
import 'package:zeni/features/notifications/data/notifications_remote_data_source.dart';
import 'package:zeni/features/notifications/domain/repositories/notifications_repository.dart';

part 'notifications_data_providers.g.dart';

@Riverpod(keepAlive: true)
NotificationsRepository notificationsRepository(Ref ref) =>
    DriftNotificationsRepository(
      ref.watch(appDatabaseProvider),
      NotificationsRemoteDataSource(ref.watch(supabaseClientProvider)),
      waiting: ref.watch(waitingChangesRepositoryProvider).watch,
    );
