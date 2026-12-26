/** `AlertStore` backed by the service-role client. */

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.120.0";
import { check } from "../supabase_store.ts";
import type { AlertStore } from "./alerts.ts";
import type { ClaimedNotification } from "./push.ts";

export class SupabaseNotificationStore implements AlertStore {
  constructor(private readonly db: SupabaseClient) {}

  async evaluateAlerts(connectionIds: string[]): Promise<void> {
    check(await this.db.rpc("evaluate_alerts", { p_connection_ids: connectionIds }));
  }

  async claim(): Promise<ClaimedNotification[]> {
    return check(await this.db.rpc("claim_notifications")) as ClaimedNotification[];
  }

  async forgetDevices(tokens: string[]): Promise<void> {
    check(await this.db.rpc("delete_devices", { p_tokens: tokens }));
  }
}
