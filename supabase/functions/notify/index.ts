/**
 * Pushes the notifications that wait for it to the phones of their users.
 * Called by the database only (`x-cron-secret` header): every morning, and as
 * soon as a member has a change to answer.
 */

import { adminClient, cronSecret, pushSender } from "../_shared/context.ts";
import { handler, json, requireCronSecret } from "../_shared/http.ts";
import { pushNotifications } from "../_shared/notifications/push.ts";
import { SupabaseNotificationStore } from "../_shared/notifications/store.ts";

Deno.serve(handler(async (request) => {
  requireCronSecret(request, cronSecret());
  const sender = pushSender();
  // Without Firebase, notifications stay in the app.
  if (sender === null) return json({ sent: 0, failed: 0 });
  return json(await pushNotifications(new SupabaseNotificationStore(adminClient()), sender));
}));
