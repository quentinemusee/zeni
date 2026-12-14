import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Tells when another member changes something shared: Realtime sends the
/// changes RLS lets the user read.
class SharingRealtime {
  /// Creates the listener.
  new(this._client);

  final SupabaseClient _client;

  /// The tables whose changes matter.
  static const tables = [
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

  /// Emits each time one of [tables] changes, until cancelled.
  Stream<void> changes() {
    late final RealtimeChannel channel;
    final controller = StreamController<void>(
      onCancel: () => _client.removeChannel(channel),
    );
    channel = _client.channel('sharing');
    for (final table in tables) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        callback: (_) => controller.add(null),
      );
    }
    channel.subscribe();
    return controller.stream;
  }
}
