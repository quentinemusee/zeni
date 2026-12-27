import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zeni/core/supabase/supabase_providers.dart';

part 'live_changes.g.dart';

/// Tells when the server has something new that does not come from this
/// phone: Realtime sends the changes RLS lets the user read.
class LiveChanges {
  /// Creates the listener.
  new(this._client);

  final SupabaseClient _client;

  /// What the members of a space share.
  static const _shared = [
    'spaces',
    'space_members',
    'account_visibilities',
    'account_sources',
    'space_requests',
    'space_request_votes',
    'shared_expenses',
    'shared_expense_shares',
    'settlements',
  ];

  /// Emits each time another member changes something shared and each time
  /// the server tells the user something, until cancelled.
  Stream<void> changes() {
    final channels = <RealtimeChannel>[];
    final controller = StreamController<void>(
      onCancel: () => Future.wait(channels.map(_client.removeChannel)),
    );

    void follow(
      String name,
      List<String> tables, {
      required PostgresChangeEvent event,
    }) {
      final channel = _client.channel(name);
      for (final table in tables) {
        channel.onPostgresChanges(
          event: event,
          schema: 'public',
          table: table,
          callback: (_) => controller.add(null),
        );
      }
      channels.add(channel.subscribe());
    }

    follow('sharing', _shared, event: PostgresChangeEvent.all);
    // On its own: a server that does not know the table yet refuses the whole
    // channel. Reading them, here or on another phone, tells nothing new.
    follow('notifications', const [
      'notifications',
    ], event: PostgresChangeEvent.insert);
    // On their own for the same reason.
    follow('contributions', const [
      'contribution_plans',
      'contributions',
    ], event: PostgresChangeEvent.all);
    follow('imports', const [
      'account_imports',
    ], event: PostgresChangeEvent.all);
    return controller.stream;
  }
}

@Riverpod(keepAlive: true)
LiveChanges liveChanges(Ref ref) =>
    LiveChanges(ref.watch(supabaseClientProvider));
