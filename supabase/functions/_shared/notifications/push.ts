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

export async function pushNotifications(outbox: Outbox, sender: PushSender): Promise<PushReport> {
  // Before anything is claimed: it would not be given again.
  await sender.prepare();
  const report: PushReport = { sent: 0, failed: 0 };
  for (
    let notifications = await outbox.claim();
    notifications.length > 0;
    notifications = await outbox.claim()
  ) {
    const pushes = notifications.flatMap((notification) =>
      notification.devices.map((device) => ({ notification, ...device }))
    );
    const gone: string[] = [];
    const results = await mapConcurrent(pushes, PUSH_CONCURRENCY, async (push) => {
      const result = await sender.send(toMessage(push.notification, push.token, push.locale));
      if (result === "gone") gone.push(push.token);
      else report.sent++;
    });
    for (const result of results) {
      if (result.status === "fulfilled") continue;
      report.failed++;
      console.error("Push failed:", String(result.reason));
    }
    if (gone.length > 0) await outbox.forgetDevices(gone);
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
