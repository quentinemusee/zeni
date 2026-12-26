/**
 * Deletes the account of the caller, for good: closes their bank consents,
 * makes them leave their shared spaces, then deletes everything about them.
 * The body must say `{ "confirm": true }`.
 */

import { deleteAccount } from "../_shared/account/delete_account.ts";
import { SupabaseAccountStore } from "../_shared/account/store.ts";
import { adminClient, bankProvider, requireUser } from "../_shared/context.ts";
import { handler, HttpError, json, readBody } from "../_shared/http.ts";

Deno.serve(handler(async (request) => {
  const admin = adminClient();
  const userId = await requireUser(admin, request);
  if ((await readBody(request)).confirm !== true) throw new HttpError(400, "invalid_request");

  await deleteAccount(
    new SupabaseAccountStore(admin),
    // Without a configured provider this fails, which stops nothing.
    async (sessionId) => await bankProvider().revoke(sessionId),
    userId,
  );
  return json({ deleted: true });
}));
