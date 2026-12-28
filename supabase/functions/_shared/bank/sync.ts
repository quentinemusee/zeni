/**
 * Synchronization of one bank connection: consent check, balances and
 * transactions of every account, and a report of what the bank returned.
 *
 * Storage goes through `SyncStore` so that the logic is testable without a
 * database.
 */

import { knownCurrency, pickBalance, pickExpectedBalance, sharedCurrency } from "./mapping.ts";
import type { PsuHeaders } from "./psu.ts";
import {
  type BankDataProvider,
  BankProviderError,
  type BankTransaction,
  type SessionState,
} from "./provider.ts";

export type SyncTrigger = "link" | "manual" | "scheduled";

export interface StoredAccount {
  /** The account written to: a common account for a source of it. */
  id: string;
  uid: string;
  name: string;
  /** Whether the account identity (IBAN fingerprint) is known. */
  identified: boolean;
}

export interface StoredTransaction {
  provider_tx_id: string | null;
  fingerprint: string;
  booked_at: string;
  value_at: string | null;
  amount_cents: number;
  currency: string;
  raw_label: string;
  counterparty: string | null;
  status: "pending" | "booked";
  merchant_category_code: string | null;
  bank_transaction_code: string | null;
  proprietary_code: string | null;
  /** Null when the bank gave no remittance line. */
  remittance_lines: string[] | null;
}

export type ConnectionStatus = "active" | "expired" | "revoked" | "error";

export interface SyncStore {
  /** Throws `SyncLimitError` past the daily budget. */
  beginSync(connectionId: string, trigger: SyncTrigger): Promise<string>;
  finishSync(
    runId: string,
    outcome: {
      succeeded: boolean;
      error: string | null;
      report: unknown;
      connectionStatus: ConnectionStatus | null;
    },
  ): Promise<void>;
  sessionId(connectionId: string): Promise<string>;
  /** The accounts a connection feeds, common accounts included. */
  accounts(connectionId: string): Promise<StoredAccount[]>;
  /** Sets the identity of the account the connection fetches by [uid]. */
  setIban(connectionId: string, uid: string, iban: string): Promise<void>;
  /**
   * Latest booked date that the bank gave to an account, or null if it gave
   * none: what a file brought does not count.
   */
  lastBookedAt(accountId: string): Promise<string | null>;
  /** Also sets the account currency when [currency] is known. */
  setBalance(
    accountId: string,
    balance: {
      cents: number;
      type: string;
      at: Date;
      currency: string | null;
      expectedCents: number | null;
    },
  ): Promise<void>;
  /** Sets the account currency, learnt from its transactions. */
  setCurrency(accountId: string, currency: string): Promise<void>;
  ingestTransactions(
    accountId: string,
    since: string | null,
    transactions: StoredTransaction[],
  ): Promise<number>;
  /** Whether the whole history of an account should be fetched once. */
  remittanceBackfillNeeded(accountId: string): Promise<boolean>;
  /** The whole history of an account was fetched, or refused. */
  remittanceBackfillDone(accountId: string): Promise<void>;
}

export class SyncLimitError extends Error {
  constructor() {
    super("Daily sync limit reached");
    this.name = "SyncLimitError";
  }
}

export type SyncOutcome = "ok" | "expired" | "rate_limited" | "failed";

/** Days fetched again before the latest booked transaction. */
export const OVERLAP_DAYS = 10;

export function addDays(isoDate: string, days: number): string {
  const date = new Date(`${isoDate}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

/**
 * Fingerprints transactions: hash of (account, status, date, amount, label,
 * rank among identical ones in the batch), so that two identical coffees on
 * the same day stay two transactions.
 */
export async function toStoredTransactions(
  accountId: string,
  transactions: BankTransaction[],
): Promise<StoredTransaction[]> {
  const seen = new Map<string, number>();
  const stored: StoredTransaction[] = [];
  for (const tx of transactions) {
    const key = [accountId, tx.status, tx.bookedAt, tx.amountCents, tx.currency, tx.rawLabel]
      .join("|");
    const rank = seen.get(key) ?? 0;
    seen.set(key, rank + 1);
    stored.push({
      provider_tx_id: tx.providerTxId,
      fingerprint: await sha256Hex(`${key}|${rank}`),
      booked_at: tx.bookedAt,
      value_at: tx.valueAt,
      amount_cents: tx.amountCents,
      currency: tx.currency,
      raw_label: tx.rawLabel,
      counterparty: tx.counterparty,
      status: tx.status,
      merchant_category_code: tx.merchantCategoryCode,
      bank_transaction_code: tx.bankTransactionCode,
      proprietary_code: tx.proprietaryCode,
      remittance_lines: tx.remittanceLines?.length ? tx.remittanceLines : null,
    });
  }
  return stored;
}

interface AccountReport {
  name: string;
  balance_types: string[];
  chosen_balance: string | null;
  /** Whether the bank saw the fetch as made with the user present. */
  attended?: boolean;
  /** Currency learnt from the balance or the transactions; null if unknown. */
  currency?: string | null;
  transactions: number;
  inserted: number;
  pending: number;
  with_bank_id: number;
  /** How many transactions carry each standard code (milestone 3 check). */
  with_mcc?: number;
  with_bank_code?: number;
  with_proprietary_code?: number;
  /** How many transactions fill each field (names only, no values). */
  filled_fields?: Record<string, number>;
  /** How many transactions have each number of remittance lines. */
  remittance_lines?: Record<string, number>;
  oldest: string | null;
  newest: string | null;
  /**
   * Whole history fetched once for the remittance lines: "done", or the
   * bank's error code when it refused.
   */
  backfill?: string;
  /** Whether the account identity is known, after this sync. */
  identified?: boolean;
  error: string | null;
  /** Raw account descriptors, known only right after a consent. */
  details?: Record<string, unknown>;
}

/** How many accounts of one connection are fetched at the same time. */
export const ACCOUNT_CONCURRENCY = 4;

/**
 * Runs [task] on every item, at most [limit] at a time, and waits for all of
 * them; the results keep the items' order.
 */
export async function mapConcurrent<T>(
  items: readonly T[],
  limit: number,
  task: (item: T, index: number) => Promise<void>,
): Promise<PromiseSettledResult<void>[]> {
  const results: PromiseSettledResult<void>[] = new Array(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const index = next++;
      try {
        await task(items[index], index);
        results[index] = { status: "fulfilled", value: undefined };
      } catch (reason) {
        results[index] = { status: "rejected", reason };
      }
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}

function countBy(keys: string[]): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const key of [...keys].sort()) counts[key] = (counts[key] ?? 0) + 1;
  return counts;
}

function errorCode(error: unknown): string {
  if (error instanceof BankProviderError) return error.code;
  return "unexpected";
}

function statusForSession(state: SessionState): ConnectionStatus | null {
  return state === "active" ? null : state;
}

/** Syncs one connection. Never throws except for `SyncLimitError`. */
export async function syncConnection(
  store: SyncStore,
  provider: BankDataProvider,
  connection: { id: string; consentExpiresAt: Date },
  trigger: SyncTrigger,
  now: Date = new Date(),
  accountDetails: ReadonlyMap<string, Record<string, unknown>> = new Map(),
  psu: PsuHeaders | null = null,
): Promise<SyncOutcome> {
  const runId = await store.beginSync(connection.id, trigger);
  const reports: AccountReport[] = [];
  try {
    if (connection.consentExpiresAt.getTime() <= now.getTime()) {
      await store.finishSync(runId, {
        succeeded: false,
        error: "session_expired",
        report: null,
        connectionStatus: "expired",
      });
      return "expired";
    }
    const sessionId = await store.sessionId(connection.id);
    const consent = await provider.consentExpiry(sessionId);
    const sessionStatus = statusForSession(consent.state);
    if (sessionStatus !== null) {
      await store.finishSync(runId, {
        succeeded: false,
        error: "session_expired",
        report: null,
        connectionStatus: sessionStatus,
      });
      return "expired";
    }

    const accounts = await store.accounts(connection.id);
    for (const account of accounts) {
      const report: AccountReport = {
        name: account.name,
        balance_types: [],
        chosen_balance: null,
        transactions: 0,
        inserted: 0,
        pending: 0,
        with_bank_id: 0,
        oldest: null,
        newest: null,
        error: null,
      };
      const details = accountDetails.get(account.uid);
      if (details !== undefined) report.details = details;
      reports.push(report);
    }
    // Accounts are independent: fetch a few at a time, so that the bank's
    // latency is paid once per batch instead of once per account.
    const settled = await mapConcurrent(accounts, ACCOUNT_CONCURRENCY, async (account, i) => {
      const report = reports[i];
      try {
        report.identified = account.identified;
        // The identity of an account linked before it existed, fetched once
        // with the user present (it would count in the unattended limit).
        if (!account.identified && psu !== null) {
          try {
            const iban = await provider.accountIban(account.uid, psu);
            if (iban !== null) {
              await store.setIban(connection.id, account.uid, iban);
              report.identified = true;
            }
          } catch {
            // Best effort: the account stays unidentified until next time.
          }
        }
        const lastBooked = await store.lastBookedAt(account.id);
        const recent = lastBooked === null ? null : addDays(lastBooked, -OVERLAP_DAYS);
        const fetchAll = async (since: string | null, headers?: PsuHeaders) => {
          const [balances, transactions] = await Promise.all([
            provider.fetchBalances(account.uid, headers),
            provider.fetchTransactions(account.uid, { since }, headers),
          ]);
          return { balances, transactions };
        };
        // A bank that needs PSU headers we cannot give gets an unattended
        // fetch instead, which counts in its daily limit.
        const fetchFrom = async (since: string | null) => {
          report.attended = psu !== null;
          try {
            return await fetchAll(since, psu ?? undefined);
          } catch (error) {
            if (
              psu === null || !(error instanceof BankProviderError) ||
              error.code !== "psu_headers_missing"
            ) {
              throw error;
            }
            report.attended = false;
            return await fetchAll(since);
          }
        };
        // Transactions imported before their remittance lines were kept:
        // the whole history is fetched once, with the user present. A bank
        // refusing it falls back to the last days, and is not asked again
        // (unless it was only busy).
        let since = recent;
        let fetched;
        let backfill = false;
        if (recent !== null && psu !== null && await store.remittanceBackfillNeeded(account.id)) {
          try {
            fetched = await fetchFrom(null);
            since = null;
            backfill = true;
            report.backfill = "done";
          } catch (error) {
            if (!(error instanceof BankProviderError)) throw error;
            if (error.code === "session_expired") throw error;
            report.backfill = error.code;
            if (error.code !== "rate_limited") await store.remittanceBackfillDone(account.id);
          }
        }
        fetched ??= await fetchFrom(since);
        const { balances, transactions } = fetched;
        report.balance_types = balances.map((balance) => balance.type);
        const balance = pickBalance(balances);
        const expected = pickExpectedBalance(balances, balance);

        // The currency comes from the amounts themselves: the balance, else
        // the one currency all fetched transactions share. Never assumed.
        const balanceCurrency = knownCurrency(balance?.currency);
        const currency = balanceCurrency ?? sharedCurrency(transactions.map((tx) => tx.currency));
        report.currency = currency;
        if (balance !== null) {
          report.chosen_balance = balance.type;
          await store.setBalance(account.id, {
            cents: balance.cents,
            type: balance.type,
            at: now,
            currency,
            expectedCents: expected?.cents ?? null,
          });
        } else if (currency !== null) {
          await store.setCurrency(account.id, currency);
        }
        const stored = await toStoredTransactions(account.id, transactions);
        report.transactions = stored.length;
        report.pending = stored.filter((tx) => tx.status === "pending").length;
        report.with_bank_id = stored.filter((tx) => tx.provider_tx_id !== null).length;
        report.with_mcc = stored.filter((tx) => tx.merchant_category_code !== null).length;
        report.with_bank_code = stored.filter((tx) => tx.bank_transaction_code !== null)
          .length;
        report.with_proprietary_code = stored.filter((tx) => tx.proprietary_code !== null)
          .length;
        const dates = stored.map((tx) => tx.booked_at).sort();
        report.filled_fields = countBy(transactions.flatMap((tx) => tx.filledFields ?? []));
        report.remittance_lines = countBy(
          transactions.map((tx) => String(tx.remittanceLines?.length ?? 0)),
        );
        report.oldest = dates[0] ?? null;
        report.newest = dates.at(-1) ?? null;
        report.inserted = await store.ingestTransactions(account.id, since, stored);
        if (backfill) await store.remittanceBackfillDone(account.id);
      } catch (error) {
        if (error instanceof BankProviderError && error.code === "session_expired") {
          throw error;
        }
        report.error = errorCode(error);
      }
    });
    // An expired session ends the run, once every account has settled.
    const rejected = settled.find((result) => result.status === "rejected");
    if (rejected !== undefined) throw rejected.reason;

    const failed = reports.length > 0 && reports.every((report) => report.error !== null);
    const rateLimited = failed && reports.every((report) => report.error === "rate_limited");
    await store.finishSync(runId, {
      succeeded: !failed,
      error: failed ? reports[0].error : null,
      report: { accounts: reports },
      connectionStatus: null,
    });
    if (rateLimited) return "rate_limited";
    return failed ? "failed" : "ok";
  } catch (error) {
    const code = errorCode(error);
    const expired = code === "session_expired";
    await store.finishSync(runId, {
      succeeded: false,
      error: code,
      report: { accounts: reports },
      connectionStatus: expired ? "expired" : null,
    });
    if (expired) return "expired";
    return code === "rate_limited" ? "rate_limited" : "failed";
  }
}
