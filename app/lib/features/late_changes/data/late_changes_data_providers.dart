import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:zeni/core/database/waiting_file.dart';
import 'package:zeni/core/storage/local_flags.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';
import 'package:zeni/features/late_changes/data/drift_waiting_changes_repository.dart';
import 'package:zeni/features/late_changes/data/late_changes_remote_data_source.dart';
import 'package:zeni/features/late_changes/data/supabase_change_sender.dart';
import 'package:zeni/features/late_changes/domain/repositories/waiting_changes_repository.dart';

part 'late_changes_data_providers.g.dart';

@Riverpod(keepAlive: true)
WaitingChangesRepository waitingChangesRepository(Ref ref) {
  final repository = DriftWaitingChangesRepository(
    ref.watch(waitingDatabaseProvider),
    ref.watch(localFlagsProvider),
    lasts: ref.watch(waitingFileProvider).lasts,
  );
  ref.onDispose(() => unawaited(repository.close()));
  return repository;
}

@Riverpod(keepAlive: true)
LateChangesRemoteDataSource lateChangesRemote(Ref ref) =>
    LateChangesRemoteDataSource(ref.watch(supabaseClientProvider));

@Riverpod(keepAlive: true)
ChangeSender changeSender(Ref ref) =>
    SupabaseChangeSender(ref.watch(lateChangesRemoteProvider));
