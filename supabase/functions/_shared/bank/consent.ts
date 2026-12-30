/** Opening and closing the consents: what the functions do around a session. */

import { type Authorization, type BankDataProvider, BankProviderError } from "./provider.ts";
import { mapConcurrent } from "./sync.ts";

/** Sessions closed at the same time by the daily job. */
const CLOSE_CONCURRENCY = 5;

/**
 * What may be written of an error. Never its text: the one of a request that
 * did not leave quotes its address, where the id of a session stands.
 */
export function errorCode(error: unknown): string {
  if (error instanceof BankProviderError) return error.code;
  return error instanceof Error ? error.name : "error";
}

/** Keeps the sessions that could not be closed, for the daily job. */
export interface OpenSessions {
  keepOpenSession(sessionId: string): Promise<void>;
  /** Those to try again now: each call counts as one attempt. */
  claimOpenSessions(): Promise<{ id: string; sessionId: string }[]>;
  forgetOpenSession(id: string): Promise<void>;
}

type Keeper = Pick<OpenSessions, "keepOpenSession">;

/**
 * Closes a consent at the provider and tells whether it did; one that stays
 * open is given to [keeper], to be tried again. A failure stops nothing: no
 * provider can keep a user from leaving.
 */
export async function closeSession(
  provider: Pick<BankDataProvider, "revoke">,
  sessionId: string,
  keeper: Keeper | null,
  what = "Could not revoke a session:",
): Promise<boolean> {
  try {
    await provider.revoke(sessionId);
    return true;
  } catch (error) {
    // Closed already, by the user at their bank or by time.
    if (error instanceof BankProviderError && error.code === "session_expired") return true;
    console.warn(what, errorCode(error));
  }
  try {
    await keeper?.keepOpenSession(sessionId);
  } catch (error) {
    console.error("Could not keep a session to close:", errorCode(error));
  }
  return false;
}

/** Tries again to close the sessions that stayed open. Never throws. */
export async function closeOpenSessions(
  provider: Pick<BankDataProvider, "revoke">,
  sessions: OpenSessions,
): Promise<void> {
  try {
    const open = await sessions.claimOpenSessions();
    const results = await mapConcurrent(open, CLOSE_CONCURRENCY, async ({ id, sessionId }) => {
      if (await closeSession(provider, sessionId, null)) await sessions.forgetOpenSession(id);
    });
    for (const result of results) {
      if (result.status === "rejected") {
        console.error("Could not forget a closed session:", errorCode(result.reason));
      }
    }
  } catch (error) {
    console.error("Could not read the sessions to close:", errorCode(error));
  }
}

/**
 * Exchanges the code a bank returned for a session, which must be the one of
 * the consumed request: at the bank that was asked for, with the mark the
 * provider gave that request (null: it gave none, or the request is older
 * than the marks). A code that comes from elsewhere was issued for another
 * request, maybe to someone else. Its session is closed and nothing is kept
 * of it.
 */
export async function redeemCode(
  provider: Pick<BankDataProvider, "completeAuthorization" | "revoke" | "sessionMark">,
  code: string,
  expected: { name: string; country: string; mark: string | null },
  keeper: Keeper,
): Promise<Authorization> {
  const authorization = await provider.completeAuthorization(code);
  const refuse = async (reason: string): Promise<never> => {
    await closeSession(
      provider,
      authorization.sessionId,
      keeper,
      "Could not revoke a foreign session:",
    );
    throw new BankProviderError("consent_rejected", reason);
  };

  const institution = authorization.institution;
  if (institution !== null && !sameInstitution(institution, expected)) {
    return await refuse("The code is for another bank");
  }
  if (expected.mark !== null) {
    // Without an answer nobody knows whose session it is: not kept either.
    const mark = await orClose(
      provider,
      authorization.sessionId,
      () => provider.sessionMark(authorization.sessionId),
      keeper,
    );
    if (mark !== null && mark !== expected.mark) {
      return await refuse("The code is for another request");
    }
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
  keeper: Keeper,
): Promise<T> {
  try {
    return await work();
  } catch (error) {
    await closeSession(provider, sessionId, keeper, "Could not revoke an unsaved session:");
    throw error;
  }
}
