/**
 * Removes a bank connection and its accounts, and closes the consent; the
 * daily bank-sync tries again when the provider does not answer.
 */

import { closeSession } from "../_shared/bank/consent.ts";
import { adminClient, bankProvider, requireUser } from "../_shared/context.ts";
import { handler, HttpError, json, readBody, requireString, UUID } from "../_shared/http.ts";
import { SupabaseSyncStore } from "../_shared/supabase_store.ts";

Deno.serve(handler(async (request) => {
  const admin = adminClient();
  const userId = await requireUser(admin, request);
  const connectionId = requireString(await readBody(request), "connection_id", UUID);
  const store = new SupabaseSyncStore(admin);

  const [connection] = await store.connections({ ownerId: userId, connectionId });
  if (connection === undefined) throw new HttpError(404, "not_found");

  const sessionId = await store.sessionId(connectionId).catch(() => null);
  if (sessionId !== null) await closeSession(bankProvider(), sessionId, store);

  const { error } = await admin.rpc("bank_delete_connection", {
    p_connection_id: connectionId,
    p_owner_id: userId,
  });
  if (error !== null) throw new Error(error.message);
  return json({ deleted: true });
}));
