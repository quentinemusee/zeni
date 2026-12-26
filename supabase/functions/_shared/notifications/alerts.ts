/** What follows a sync: the alerts it gives rise to, then their pushes. */

import { type Outbox, pushNotifications, type PushSender } from "./push.ts";

export interface AlertStore extends Outbox {
  /** Writes the notifications these connections, just synced, give rise to. */
  evaluateAlerts(connectionIds: string[]): Promise<void>;
}

/**
 * [sender] gives null when nothing is pushed for now: the notifications wait
 * for the next push. Never fails, the sync did what was asked.
 */
export async function raiseAlerts(
  store: AlertStore,
  sender: () => PushSender | null,
  connectionIds: string[],
): Promise<void> {
  if (connectionIds.length === 0) return;
  try {
    await store.evaluateAlerts(connectionIds);
    const push = sender();
    if (push !== null) await pushNotifications(store, push);
  } catch (error) {
    console.error("Alerts after a sync failed:", String(error));
  }
}
