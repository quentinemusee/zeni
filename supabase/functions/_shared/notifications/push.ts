/** Pushes the notifications that wait for it to the phones of their users. */

import { mapConcurrent } from "../bank/sync.ts";
import { type Locale, type NotificationContent, pushText } from "./texts.ts";

/** A row of `claim_notifications`. */
export interface ClaimedNotification extends NotificationContent {
  id: string;
  space_id: string | null;
  devices: { token: string; locale: Locale }[];
}

export interface Outbox {
  /**
   * Takes the next notifications to push, none when all are pushed. Each is
   * given once, whatever becomes of its push.
   */
  claim(): Promise<ClaimedNotification[]>;
  /**
   * Gives back claimed notifications of which nothing was sent: the next run
   * takes them again.
   */
  release(ids: string[]): Promise<void>;
  forgetDevices(tokens: string[]): Promise<void>;
}

export interface PushMessage {
  /** The phone it goes to. */
  token: string;
  title: string;
  body: string;
  /** What the app opens when it is tapped. */
  data: Record<string, string>;
  /** Whether it is worth waking the phone up. */
  urgent: boolean;
}

export interface PushSender {
  /** Gets ready to send, or fails when nothing can be sent. */
  prepare(): Promise<void>;
  /**
   * Fails when the message was not sent. `gone`: the app is no longer
   * installed there, the phone can be forgotten.
   */
  send(message: PushMessage): Promise<"sent" | "gone">;
}

export interface PushReport {
  sent: number;
  failed: number;
}

/** FCM takes one message per request. */
const PUSH_CONCURRENCY = 10;

/**
 * How many notifications a run claims at a time: what is claimed and not
 * sent when a run dies is lost, so little is.
 */
export const CLAIM_SIZE = 20;

/** The phones one notification goes to, whatever the claim gives. */
export const MAX_DEVICES = 10;

/**
 * How long a run sends for. Past it, it gives back what it has not started
 * and leaves the rest to the next run: one user with many notifications or
 * phones that do not answer delays the others, and no longer loses theirs.
 */
const PUSH_BUDGET_MS = 60_000;

export interface PushOptions {
  budgetMs?: number;
  /** Milliseconds, as `Date.now`. */
  now?: () => number;
}

export async function pushNotifications(
  outbox: Outbox,
  sender: PushSender,
  { budgetMs = PUSH_BUDGET_MS, now = Date.now }: PushOptions = {},
): Promise<PushReport> {
  // Before anything is claimed: it would not be given again.
  await sender.prepare();
  const report: PushReport = { sent: 0, failed: 0 };
  const deadline = now() + budgetMs;
  while (now() < deadline) {
    const notifications = await outbox.claim();
    if (notifications.length === 0) break;
    const pushes = notifications.flatMap((notification) =>
      notification.devices.slice(0, MAX_DEVICES).map((device) => ({ notification, ...device }))
    );
    const gone: string[] = [];
    const started = new Set<string>();
    const late = new Set<string>();
    const results = await mapConcurrent(pushes, PUSH_CONCURRENCY, async (push) => {
      const { id } = push.notification;
      if (now() >= deadline) {
        // Not one that some phones already have: they would get it twice.
        if (!started.has(id)) late.add(id);
        return;
      }
      started.add(id);
      const result = await sender.send(toMessage(push.notification, push.token, push.locale));
      if (result === "gone") gone.push(push.token);
      else report.sent++;
    });
    for (const result of results) {
      if (result.status === "fulfilled") continue;
      report.failed++;
      console.error("Push failed:", String(result.reason));
    }
    try {
      if (gone.length > 0) await outbox.forgetDevices(gone);
    } finally {
      // Whatever happened to the cleaning: what is claimed and not released
      // is never sent.
      if (late.size > 0) {
        console.error(`Push run out of time: ${late.size} notifications wait for the next one`);
        await outbox.release([...late]);
      }
    }
  }
  return report;
}

function toMessage(
  notification: ClaimedNotification,
  token: string,
  locale: Locale,
): PushMessage {
  const { id, kind, space_id } = notification;
  return {
    token,
    ...pushText(notification, locale),
    // FCM only carries strings.
    data: { notification_id: id, kind, ...(space_id === null ? {} : { space_id }) },
    // Another member waits for the answer.
    urgent: kind === "change_request",
  };
}
