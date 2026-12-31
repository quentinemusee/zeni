/** `SyncStore` and connection queries backed by the service-role client. */

import type { SupabaseClient } from "npm:@supabase/supabase-js@2.120.0";
import type { OpenSessions } from "./bank/consent.ts";
import type { BankAccount } from "./bank/provider.ts";
import {
  type ConnectionStatus,
  type StoredAccount,
  type StoredTransaction,
  SyncLimitError,
  type SyncStore,
  type SyncTrigger,
} from "./bank/sync.ts";

interface PostgrestLikeError {
  code?: string;
  message: string;
}

/** The data of a query, or an error for the logs. */
export function check<T>(result: { data: T; error: PostgrestLikeError | null }): T {
  if (result.error !== null) {
    throw new Error(`Database error ${result.error.code ?? ""}: ${result.error.message}`);
  }
  return result.data;
}

export interface ConnectionRow {
  id: string;
  owner_id: string;
  institution_name: string;
  institution_country: string;
  consent_expires_at: string;
  status: ConnectionStatus;
}

export class SupabaseSyncStore implements SyncStore, OpenSessions {
  constructor(private readonly db: SupabaseClient) {}

  async beginSync(connectionId: string, trigger: SyncTrigger): Promise<string> {
    const { data, error } = await this.db.rpc("bank_begin_sync", {
      p_connection_id: connectionId,
      p_trigger: trigger,
    });
    if (error?.code === "Z0429") throw new SyncLimitError();
    return check({ data: data as string, error });
  }

  async finishSync(
    runId: string,
    outcome: {
      succeeded: boolean;
      error: string | null;
      report: unknown;
      connectionStatus: ConnectionStatus | null;
    },
  ): Promise<void> {
    check(
      await this.db.rpc("bank_finish_sync", {
        p_run_id: runId,
        p_succeeded: outcome.succeeded,
        p_error: outcome.error,
        p_report: outcome.report,
        p_connection_status: outcome.connectionStatus,
      }),
    );
  }

  async sessionId(connectionId: string): Promise<string> {
    const sessionId = check(
      await this.db.rpc("bank_session_id", { p_connection_id: connectionId }),
    ) as string | null;
    if (sessionId === null) throw new Error("Connection has no session");
    return sessionId;
  }

  async keepOpenSession(sessionId: string): Promise<void> {
    check(await this.db.rpc("bank_keep_session_to_close", { p_session_id: sessionId }));
  }

  async claimOpenSessions(): Promise<{ id: string; sessionId: string }[]> {
    const rows = check(await this.db.rpc("bank_claim_sessions_to_close")) as {
      id: string;
      session_id: string;
    }[];
    return rows.map((row) => ({ id: row.id, sessionId: row.session_id }));
  }

  async forgetOpenSession(id: string): Promise<void> {
    check(await this.db.rpc("bank_session_closed", { p_id: id }));
  }

  async accounts(connectionId: string): Promise<StoredAccount[]> {
    return check(
      await this.db.rpc("bank_connection_accounts", { p_connection_id: connectionId }),
    ) as StoredAccount[];
  }

  async setIban(connectionId: string, uid: string, iban: string): Promise<void> {
    check(
      await this.db.rpc("bank_set_account_iban", {
        p_connection_id: connectionId,
        p_account_uid: uid,
        p_iban: iban,
      }),
    );
  }

  // Not what a file brought: the bank was not asked for these days, and
  // would never be asked for those before the last line of the file.
  async lastBookedAt(accountId: string): Promise<string | null> {
    const row = check(
      await this.db
        .from("transactions")
        .select("booked_at")
        .eq("account_id", accountId)
        .eq("status", "booked")
        .is("import_id", null)
        .order("booked_at", { ascending: false })
        .limit(1)
        .maybeSingle(),
    ) as { booked_at: string } | null;
    return row?.booked_at ?? null;
  }

  async setBalance(
    accountId: string,
    balance: {
      cents: number;
      type: string;
      at: Date;
      currency: string | null;
      expectedCents: number | null;
    },
  ): Promise<void> {
    check(
      await this.db.rpc("bank_set_account_balance", {
        p_account_id: accountId,
        p_balance_cents: balance.cents,
        p_balance_type: balance.type,
        p_balance_at: balance.at.toISOString(),
        p_currency: balance.currency,
        p_expected_balance_cents: balance.expectedCents,
      }),
    );
  }

  async setCurrency(accountId: string, currency: string): Promise<void> {
    check(
      await this.db.rpc("bank_set_account_currency", {
        p_account_id: accountId,
        p_currency: currency,
      }),
    );
  }

  async ingestTransactions(
    accountId: string,
    since: string | null,
    transactions: StoredTransaction[],
  ): Promise<number> {
    return check(
      await this.db.rpc("bank_ingest_transactions", {
        p_account_id: accountId,
        p_since: since,
        p_transactions: transactions,
      }),
    ) as number;
  }

  async remittanceBackfillNeeded(accountId: string): Promise<boolean> {
    return check(
      await this.db.rpc("bank_remittance_backfill_needed", { p_account_id: accountId }),
    ) as boolean;
  }

  async remittanceBackfillDone(accountId: string): Promise<void> {
    check(await this.db.rpc("bank_remittance_backfill_done", { p_account_id: accountId }));
  }

  async upsertAccount(connectionId: string, account: BankAccount): Promise<string> {
    return check(
      await this.db.rpc("bank_upsert_account", {
        p_connection_id: connectionId,
        p_provider_account_ref: account.ref,
        p_provider_account_uid: account.uid,
        p_name: account.name,
        p_kind: account.kind,
        p_iban_masked: account.ibanMasked,
        p_currency: account.currency,
        p_is_card: account.isCard,
        p_iban: account.iban,
      }),
    ) as string;
  }

  async connections(
    filter: { ownerId?: string; connectionId?: string; status?: ConnectionStatus },
  ): Promise<ConnectionRow[]> {
    let query = this.db
      .from("bank_connections")
      .select(
        "id, owner_id, institution_name, institution_country, consent_expires_at, status",
      );
    if (filter.ownerId !== undefined) query = query.eq("owner_id", filter.ownerId);
    if (filter.connectionId !== undefined) query = query.eq("id", filter.connectionId);
    if (filter.status !== undefined) query = query.eq("status", filter.status);
    return check(await query) as ConnectionRow[];
  }
}
