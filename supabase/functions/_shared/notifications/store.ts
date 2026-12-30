/** `AlertStore` backed by the service-role client. */

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.120.0";
import { check } from "../supabase_store.ts";
import type { AlertStore } from "./alerts.ts";
import { CLAIM_SIZE, type ClaimedNotification } from "./push.ts";

export class SupabaseNotificationStore implements AlertStore {
  constructor(private readonly db: SupabaseClient) {}

  async evaluateAlerts(connectionIds: string[]): Promise<void> {
    check(await this.db.rpc("evaluate_alerts", { p_connection_ids: connectionIds }));
  }

  async claim(): Promise<ClaimedNotification[]> {
    return check(
      await this.db.rpc("claim_notifications", { p_limit: CLAIM_SIZE }),
    ) as ClaimedNotification[];
  }

  async release(ids: string[]): Promise<void> {
    check(await this.db.rpc("release_notifications", { p_ids: ids }));
  }

  async forgetDevices(tokens: string[]): Promise<void> {
    check(await this.db.rpc("delete_devices", { p_tokens: tokens }));
  }
}
