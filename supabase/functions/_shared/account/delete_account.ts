/** Deletes an account and everything about its user. */

import { errorCode } from "../bank/consent.ts";

export interface AccountStore {
  /** The open sessions of the user at their banks. */
  bankSessions(userId: string): Promise<string[]>;
  /**
   * Leaves the shared spaces and removes what deleting the user would not:
   * see `prepare_account_deletion`. Changes nothing when it was done before.
   */
  prepareDeletion(userId: string): Promise<void>;
  /** Deletes the user, whose data goes with them. Fine if already deleted. */
  deleteUser(userId: string): Promise<void>;
}

/** How long the banks may hold the deletion back. */
const REVOKE_TIMEOUT_MS = 10_000;

/**
 * Every step may be done again: when one fails, the user is still there and
 * can ask again. Closing the consents is best effort, no provider can keep
 * an account from being deleted: what stays open expires by itself.
 */
export async function deleteAccount(
  store: AccountStore,
  revoke: (sessionId: string) => Promise<void>,
  userId: string,
  timeoutMs = REVOKE_TIMEOUT_MS,
): Promise<void> {
  // First: the next step forgets the sessions.
  const sessions = await store.bankSessions(userId);
  await Promise.all(sessions.map(async (sessionId) => {
    try {
      await within(timeoutMs, revoke(sessionId));
    } catch (error) {
      // Not its text, which may quote the session.
      console.warn("Could not revoke a session:", errorCode(error));
    }
  }));
  await store.prepareDeletion(userId);
  await store.deleteUser(userId);
}

async function within(timeoutMs: number, work: Promise<void>): Promise<void> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const timeout = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(new TimedOut()), timeoutMs);
  });
  try {
    await Promise.race([work, timeout]);
  } finally {
    clearTimeout(timer);
  }
}

class TimedOut extends Error {
  override name = "TimedOut";
}
