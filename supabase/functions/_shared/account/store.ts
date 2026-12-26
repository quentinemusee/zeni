/** `AccountStore` backed by the service-role client. */

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.120.0";
import { check, SupabaseSyncStore } from "../supabase_store.ts";
import type { AccountStore } from "./delete_account.ts";

export class SupabaseAccountStore implements AccountStore {
  readonly #banks: SupabaseSyncStore;

  constructor(private readonly db: SupabaseClient) {
    this.#banks = new SupabaseSyncStore(db);
  }

  async bankSessions(userId: string): Promise<string[]> {
    const connections = await this.#banks.connections({ ownerId: userId });
    const sessions = await Promise.all(
      connections.map(({ id }) => this.#banks.sessionId(id).catch(() => null)),
    );
    return sessions.filter((session) => session !== null);
  }

  async prepareDeletion(userId: string): Promise<void> {
    check(await this.db.rpc("prepare_account_deletion", { p_user_id: userId }));
  }

  async deleteUser(userId: string): Promise<void> {
    const { error } = await this.db.auth.admin.deleteUser(userId);
    if (error !== null && error.code !== "user_not_found") {
      throw new Error(`Auth error ${error.status ?? ""}: ${error.code ?? error.name}`);
    }
  }
}
