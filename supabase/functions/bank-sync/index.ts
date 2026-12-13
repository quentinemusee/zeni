/**
 * Syncs bank connections.
 * - From the app (user JWT): the user's active connections, or one of them.
 * - From pg_cron (`x-cron-secret` header): every active connection.
 */

import { type PsuHeaders, psuHeadersFrom } from "../_shared/bank/psu.ts";
import { syncConnection, SyncLimitError, type SyncOutcome } from "../_shared/bank/sync.ts";
import { adminClient, bankProvider, cronSecret, requireUser } from "../_shared/context.ts";
import {
  handler,
  HttpError,
  json,
  optionalString,
  readBody,
  safeEqual,
  UUID,
} from "../_shared/http.ts";
import { type ConnectionRow, SupabaseSyncStore } from "../_shared/supabase_store.ts";

Deno.serve(handler(async (request) => {
  const admin = adminClient();
  const store = new SupabaseSyncStore(admin);
  const body = await readBody(request);

  const headerSecret = request.headers.get("x-cron-secret");
  const expectedSecret = cronSecret();
  let connections: ConnectionRow[];
  let trigger: "manual" | "scheduled";
  let psu: PsuHeaders | null = null;
  if (headerSecret !== null) {
    if (expectedSecret === null || !safeEqual(headerSecret, expectedSecret)) {
      throw new HttpError(401, "unauthorized");
    }
    trigger = "scheduled";
    connections = await store.connections({ status: "active" });
  } else {
    const userId = await requireUser(admin, request);
    const connectionId = optionalString(body, "connection_id", UUID);
    trigger = "manual";
    psu = psuHeadersFrom(request);
    connections = await store.connections({
      ownerId: userId,
      status: "active",
      ...(connectionId === null ? {} : { connectionId }),
    });
  }

  const provider = bankProvider();
  // Connections are different banks: sync them all at the same time.
  const results = await Promise.all(connections.map(async (connection) => {
    let outcome: SyncOutcome;
    try {
      outcome = await syncConnection(
        store,
        provider,
        { id: connection.id, consentExpiresAt: new Date(connection.consent_expires_at) },
        trigger,
        new Date(),
        new Map(),
        psu,
      );
    } catch (error) {
      if (!(error instanceof SyncLimitError)) {
        console.error(`Sync of ${connection.id} failed`, error);
        outcome = "failed";
      } else {
        outcome = "rate_limited";
      }
    }
    return { connection_id: connection.id, outcome };
  }));
  return json({ results });
}));
