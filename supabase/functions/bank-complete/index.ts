/**
 * Completes a consent flow with the code the bank returned to the app:
 * stores the session and the accounts, then runs the first sync with the
 * longest history the bank gives.
 */

import { psuHeadersFrom } from "../_shared/bank/psu.ts";
import { syncConnection, SyncLimitError, type SyncOutcome } from "../_shared/bank/sync.ts";
import {
  adminClient,
  bankProvider,
  inBackground,
  pushSender,
  requireUser,
} from "../_shared/context.ts";
import { handler, HttpError, json, readBody, requireString, UUID } from "../_shared/http.ts";
import { raiseAlerts } from "../_shared/notifications/alerts.ts";
import { SupabaseNotificationStore } from "../_shared/notifications/store.ts";
import { SupabaseSyncStore } from "../_shared/supabase_store.ts";

Deno.serve(handler(async (request) => {
  const admin = adminClient();
  const userId = await requireUser(admin, request);
  const body = await readBody(request);
  const code = requireString(body, "code");
  const state = requireString(body, "state", UUID);

  const { data: requests, error } = await admin.rpc("bank_consume_auth_request", {
    p_state: state,
    p_owner_id: userId,
  });
  if (error?.code === "42501") throw new HttpError(403, "invalid_state");
  if (error !== null) throw new Error(error.message);
  const authRequest = (requests as {
    connection_id: string | null;
    institution_name: string;
    institution_country: string;
  }[])[0];

  const provider = bankProvider();
  const store = new SupabaseSyncStore(admin);
  const authorization = await provider.completeAuthorization(code);

  let previousSession: string | null = null;
  if (authRequest.connection_id !== null) {
    previousSession = await store.sessionId(authRequest.connection_id).catch(() => null);
  }

  const { data: connectionId, error: saveError } = await admin.rpc("bank_save_connection", {
    p_owner_id: userId,
    p_connection_id: authRequest.connection_id,
    p_provider: provider.id,
    p_session_id: authorization.sessionId,
    p_institution_name: authRequest.institution_name,
    p_institution_country: authRequest.institution_country,
    p_consent_expires_at: authorization.consentExpiresAt.toISOString(),
  });
  if (saveError !== null) throw new Error(saveError.message);

  if (previousSession !== null && previousSession !== authorization.sessionId) {
    await provider.revoke(previousSession).catch((revokeError) =>
      console.warn("Could not revoke the previous session", revokeError)
    );
  }

  const details = new Map<string, Record<string, unknown>>();
  for (const account of authorization.accounts) {
    await store.upsertAccount(connectionId as string, account);
    details.set(account.uid, {
      cash_account_type: account.cashAccountType,
      product: account.product,
      kind_guess: account.kind,
      currency: account.currency,
      has_iban: account.ibanMasked !== null,
    });
  }

  let sync: SyncOutcome;
  try {
    sync = await syncConnection(
      store,
      provider,
      { id: connectionId as string, consentExpiresAt: authorization.consentExpiresAt },
      "link",
      new Date(),
      details,
      psuHeadersFrom(request),
    );
  } catch (syncError) {
    if (!(syncError instanceof SyncLimitError)) throw syncError;
    sync = "rate_limited";
  }
  await inBackground(raiseAlerts(
    new SupabaseNotificationStore(admin),
    pushSender,
    sync === "ok" ? [connectionId as string] : [],
  ));
  return json({ connection_id: connectionId, accounts: authorization.accounts.length, sync });
}));
