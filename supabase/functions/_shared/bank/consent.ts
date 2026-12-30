/** Opening and closing the consents: what the functions do around a session. */

import { type Authorization, type BankDataProvider, BankProviderError } from "./provider.ts";

/**
 * What may be written of an error. Never its text: the one of a request that
 * did not leave quotes its address, where the id of a session stands.
 */
export function errorCode(error: unknown): string {
  if (error instanceof BankProviderError) return error.code;
  return error instanceof Error ? error.name : "error";
}

/**
 * Closes a consent at the provider and tells whether it did. A failure stops
 * nothing: no provider can keep a user from leaving.
 */
export async function closeSession(
  provider: Pick<BankDataProvider, "revoke">,
  sessionId: string,
  what = "Could not revoke a session:",
): Promise<boolean> {
  try {
    await provider.revoke(sessionId);
    return true;
  } catch (error) {
    console.warn(what, errorCode(error));
    return false;
  }
}

/**
 * Exchanges the code a bank returned for a session, which must be one of
 * [expected]: the bank that the consumed request asked for. A code that
 * comes from elsewhere was issued for another request, maybe to someone else.
 * Its session is closed and nothing is kept of it.
 */
export async function redeemCode(
  provider: Pick<BankDataProvider, "completeAuthorization" | "revoke">,
  code: string,
  expected: { name: string; country: string },
): Promise<Authorization> {
  const authorization = await provider.completeAuthorization(code);
  const institution = authorization.institution;
  if (institution !== null && !sameInstitution(institution, expected)) {
    await closeSession(provider, authorization.sessionId, "Could not revoke a foreign session:");
    throw new BankProviderError("consent_rejected", "The code is for another bank");
  }
  return authorization;
}

function sameInstitution(
  a: { name: string; country: string },
  b: { name: string; country: string },
): boolean {
  const key = (text: string) => text.trim().toLowerCase();
  return key(a.name) === key(b.name) && key(a.country) === key(b.country);
}

/**
 * Runs [work] with a session that nothing records yet. When it fails, the
 * session is closed: nobody could ever do it afterwards.
 */
export async function orClose<T>(
  provider: Pick<BankDataProvider, "revoke">,
  sessionId: string,
  work: () => Promise<T>,
): Promise<T> {
  try {
    return await work();
  } catch (error) {
    await closeSession(provider, sessionId, "Could not revoke an unsaved session:");
    throw error;
  }
}
