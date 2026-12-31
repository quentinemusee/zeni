/**
 * Starts a consent flow: returns the bank URL to open. With `connection_id`,
 * renews the consent of an existing connection (reconnection).
 */

import { adminClient, bankProvider, bankRedirectUrl, requireUser } from "../_shared/context.ts";
import {
  COUNTRY,
  handler,
  HttpError,
  json,
  optionalString,
  readBody,
  requireString,
  UUID,
} from "../_shared/http.ts";

/** Consents last at most 180 days in Zeni, less if the bank says so. */
const MAX_CONSENT_SECONDS = 180 * 24 * 3600;

Deno.serve(handler(async (request) => {
  const admin = adminClient();
  const userId = await requireUser(admin, request);
  const body = await readBody(request);
  const name = requireString(body, "name");
  const country = requireString(body, "country", COUNTRY);
  const connectionId = optionalString(body, "connection_id", UUID);

  const provider = bankProvider();
  const institution = (await provider.listInstitutions(country))
    .find((candidate) => candidate.name === name);
  if (institution === undefined) throw new HttpError(400, "invalid_request");

  const seconds = Math.min(
    institution.maxConsentSeconds ?? MAX_CONSENT_SECONDS,
    MAX_CONSENT_SECONDS,
  );
  const { data: state, error } = await admin.rpc("bank_create_auth_request", {
    p_owner_id: userId,
    p_institution_name: name,
    p_institution_country: country,
    p_connection_id: connectionId,
  });
  if (error?.code === "42501") throw new HttpError(404, "not_found");
  if (error !== null) throw new Error(error.message);

  const { url, mark } = await provider.startAuthorization({
    institution: { name, country },
    redirectUrl: bankRedirectUrl(),
    state: state as string,
    validUntil: new Date(Date.now() + (seconds - 60) * 1000),
  });
  // Ties the code the bank will return to this request. Without it the code is
  // only checked against the bank: that must not keep anyone from linking one.
  if (mark !== null) {
    const { error: markError } = await admin.rpc("bank_mark_auth_request", {
      p_state: state,
      p_mark: mark,
    });
    if (markError !== null) console.error("Could not mark a request:", markError.code);
  }
  return json({ url });
}));
