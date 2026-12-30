/**
 * Enable Banking implementation of `BankDataProvider`.
 *
 * API reference: https://enablebanking.com/docs/api/reference/
 * Every request carries an RS256 JWT signed with the application's private
 * key (`kid` = application id). Sandbox and production share the host; the
 * environment is a property of the application.
 */

import { importRsaPrivateKey, signJwt } from "./jwt.ts";
import { guessAccountKind, knownCurrency, maskIban, parseAmountToMinorUnits } from "./mapping.ts";
import type { PsuHeaders } from "./psu.ts";
import {
  type Authorization,
  type Balance,
  type BankAccount,
  type BankDataProvider,
  BankProviderError,
  type BankTransaction,
  type Institution,
  type SessionState,
  type StartAuthorizationRequest,
  type StartedAuthorization,
  type TransactionQuery,
  type TransactionStatus,
} from "./provider.ts";

export const ENABLE_BANKING_API = "https://api.enablebanking.com";

/** Tokens live one hour; the API accepts at most 24 hours. */
const TOKEN_TTL_SECONDS = 3600;

/** Guards against a pagination loop. */
const MAX_PAGES = 200;

export interface EnableBankingOptions {
  applicationId: string;
  privateKeyPem: string;
  baseUrl?: string;
  fetch?: typeof fetch;
  now?: () => Date;
}

// --- Enable Banking wire types (never exported) ---------------------------

interface EbAmount {
  amount: string;
  currency: string;
}

interface EbAspsp {
  name: string;
  country: string;
  logo?: string | null;
  maximum_consent_validity?: number | null;
}

interface EbAccount {
  uid: string;
  identification_hash?: string | null;
  account_id?: { iban?: string | null } | null;
  name?: string | null;
  details?: string | null;
  product?: string | null;
  cash_account_type?: string | null;
  currency?: string | null;
}

interface EbSession {
  session_id: string;
  accounts: EbAccount[];
  access: { valid_until: string };
  aspsp?: { name?: string | null; country?: string | null } | null;
}

interface EbBalance {
  balance_amount: EbAmount;
  balance_type: string;
  reference_date?: string | null;
  last_change_date_time?: string | null;
}

interface EbParty {
  name?: string | null;
}

interface EbBankTransactionCode {
  description?: string | null;
  code?: string | null;
  sub_code?: string | null;
}

interface EbTransaction {
  entry_reference?: string | null;
  transaction_amount: EbAmount;
  credit_debit_indicator: string;
  status: string;
  booking_date?: string | null;
  value_date?: string | null;
  transaction_date?: string | null;
  remittance_information?: string[] | null;
  creditor?: EbParty | null;
  debtor?: EbParty | null;
  note?: string | null;
  merchant_category_code?: string | null;
  bank_transaction_code?: EbBankTransactionCode | null;
  proprietary_bank_transaction_code?: EbBankTransactionCode | null;
}

interface EbErrorBody {
  error?: string;
  code?: number;
  message?: string;
  detail?: unknown;
}

// --- Conversions -----------------------------------------------------------

export function toInstitution(aspsp: EbAspsp): Institution {
  return {
    name: aspsp.name,
    country: aspsp.country,
    logoUrl: aspsp.logo ?? null,
    maxConsentSeconds: aspsp.maximum_consent_validity ?? null,
  };
}

export function toBankAccount(account: EbAccount): BankAccount {
  const name = account.name?.trim() || account.product?.trim() ||
    account.details?.trim() || "Account";
  const cashAccountType = account.cash_account_type ?? null;
  const product = account.product ?? null;
  return {
    ref: account.identification_hash ?? account.uid,
    uid: account.uid,
    name,
    kind: guessAccountKind(cashAccountType, product, account.name ?? null, account.details ?? null),
    ibanMasked: maskIban(account.account_id?.iban),
    iban: account.account_id?.iban?.trim() || null,
    currency: knownCurrency(account.currency),
    isCard: cashAccountType?.toUpperCase() === "CARD",
    cashAccountType,
    product,
  };
}

export function toBalance(balance: EbBalance): Balance {
  const at = balance.last_change_date_time ?? balance.reference_date ?? null;
  return {
    type: balance.balance_type,
    cents: parseAmountToMinorUnits(
      balance.balance_amount.amount,
      balance.balance_amount.currency,
    ),
    currency: balance.balance_amount.currency,
    at: at === null ? null : new Date(at),
  };
}

const PENDING_STATUSES = new Set(["PDNG", "HOLD", "SCHD"]);
const DROPPED_STATUSES = new Set(["CNCL", "RJCT"]);

/** Returns null for cancelled, rejected or undated transactions. */
export function toBankTransaction(tx: EbTransaction): BankTransaction | null {
  if (DROPPED_STATUSES.has(tx.status)) return null;
  const bookedAt = tx.booking_date ?? tx.transaction_date ?? tx.value_date;
  if (!bookedAt) return null;
  const currency = tx.transaction_amount.currency;
  const magnitude = Math.abs(
    parseAmountToMinorUnits(tx.transaction_amount.amount, currency),
  );
  const isDebit = tx.credit_debit_indicator === "DBIT";
  const counterpartyParty = isDebit ? tx.creditor : tx.debtor;
  const lines = (tx.remittance_information ?? [])
    .map((line) => line.trim())
    .filter((line) => line.length > 0);
  const label = lines.join(" ");
  const status: TransactionStatus = PENDING_STATUSES.has(tx.status) ? "pending" : "booked";
  return {
    providerTxId: tx.entry_reference?.trim() || null,
    bookedAt,
    valueAt: tx.value_date ?? null,
    amountCents: isDebit ? -magnitude : magnitude,
    currency,
    rawLabel: label || counterpartyParty?.name?.trim() || tx.note?.trim() || "",
    counterparty: counterpartyParty?.name?.trim() || null,
    status,
    merchantCategoryCode: merchantCategoryCode(tx.merchant_category_code),
    bankTransactionCode: joinCode(tx.bank_transaction_code),
    proprietaryCode: joinCode(tx.proprietary_bank_transaction_code),
    filledFields: filledPaths(tx),
    remittanceLines: lines,
  };
}

/**
 * Paths of the non-empty leaves of [value], sorted, without the values:
 * `{a: {b: "x"}, c: ["y"]}` gives `["a.b", "c[]"]`.
 */
export function filledPaths(value: unknown, prefix = ""): string[] {
  const paths = new Set<string>();
  const walk = (node: unknown, path: string) => {
    if (node === null || node === undefined) return;
    if (Array.isArray(node)) {
      for (const item of node) walk(item, `${path}[]`);
    } else if (typeof node === "object") {
      for (const [key, child] of Object.entries(node)) {
        walk(child, path === "" ? key : `${path}.${key}`);
      }
    } else if (typeof node !== "string" || node.trim() !== "") {
      paths.add(path);
    }
  };
  walk(value, prefix);
  return [...paths].sort();
}

/** A four-digit ISO 18245 code, or null. */
export function merchantCategoryCode(code: string | null | undefined): string | null {
  const trimmed = code?.trim() ?? "";
  return /^\d{4}$/.test(trimmed) ? trimmed : null;
}

/** "code-sub_code" (either part may be missing), or null when both are. */
export function joinCode(code: EbBankTransactionCode | null | undefined): string | null {
  const parts = [code?.code?.trim(), code?.sub_code?.trim()]
    .filter((part): part is string => !!part);
  return parts.length === 0 ? null : parts.join("-");
}

const SESSION_STATES: Record<string, SessionState> = {
  AUTHORIZED: "active",
  RETURNED_FROM_BANK: "active",
  PENDING_AUTHORIZATION: "active",
  EXPIRED: "expired",
  CLOSED: "revoked",
  REVOKED: "revoked",
  CANCELLED: "revoked",
  INVALID: "revoked",
};

export function errorFromResponse(status: number, body: EbErrorBody | null): BankProviderError {
  const code = body?.error ?? "";
  const message = `Enable Banking ${status} ${code}`.trim();
  if (code === "PSU_HEADER_NOT_PROVIDED") {
    return new BankProviderError("psu_headers_missing", message);
  }
  if (status === 429 || code.includes("RATE_LIMIT")) {
    return new BankProviderError("rate_limited", message);
  }
  if (code.includes("SESSION") || code.includes("EXPIRED") || code.includes("CONSENT")) {
    return new BankProviderError("session_expired", message);
  }
  if (code.includes("AUTHORIZATION") || code === "WRONG_AUTHORIZATION_CODE") {
    return new BankProviderError("consent_rejected", message);
  }
  if (status >= 500 || code.startsWith("ASPSP")) {
    return new BankProviderError("unavailable", message);
  }
  if (status >= 400 && status < 500 && status !== 401) {
    return new BankProviderError("invalid_request", message);
  }
  return new BankProviderError("unexpected", message);
}

// --- Provider --------------------------------------------------------------

export class EnableBankingProvider implements BankDataProvider {
  readonly id = "enable_banking";

  readonly #applicationId: string;
  readonly #privateKeyPem: string;
  readonly #baseUrl: string;
  readonly #fetch: typeof fetch;
  readonly #now: () => Date;
  #key: Promise<CryptoKey> | null = null;
  #token: { value: string; expiresAt: number } | null = null;

  constructor(options: EnableBankingOptions) {
    this.#applicationId = options.applicationId;
    this.#privateKeyPem = options.privateKeyPem;
    this.#baseUrl = options.baseUrl ?? ENABLE_BANKING_API;
    this.#fetch = options.fetch ?? fetch;
    this.#now = options.now ?? (() => new Date());
  }

  async listInstitutions(country: string): Promise<Institution[]> {
    const body = await this.#request<{ aspsps: EbAspsp[] }>(
      "GET",
      `/aspsps?country=${encodeURIComponent(country)}&psu_type=personal&service=AIS`,
    );
    return body.aspsps.map(toInstitution);
  }

  async startAuthorization(request: StartAuthorizationRequest): Promise<StartedAuthorization> {
    const body = await this.#request<{ url: string; psu_id_hash?: string | null }>(
      "POST",
      "/auth",
      {
        access: { valid_until: request.validUntil.toISOString() },
        aspsp: request.institution,
        state: request.state,
        redirect_url: request.redirectUrl,
        psu_type: "personal",
        // Their only trace of who asks: a new one each time, which tells their
        // requests apart and nothing of the user.
        psu_id: request.state,
      },
    );
    return { url: body.url, mark: body.psu_id_hash || null };
  }

  async completeAuthorization(code: string): Promise<Authorization> {
    const session = await this.#request<EbSession>("POST", "/sessions", { code });
    return {
      sessionId: session.session_id,
      consentExpiresAt: new Date(session.access.valid_until),
      accounts: session.accounts.map(toBankAccount),
      institution: session.aspsp?.name && session.aspsp.country
        ? { name: session.aspsp.name, country: session.aspsp.country }
        : null,
    };
  }

  async sessionMark(sessionId: string): Promise<string | null> {
    const session = await this.#request<{ psu_id_hash?: string | null }>(
      "GET",
      `/sessions/${encodeURIComponent(sessionId)}`,
    );
    return session.psu_id_hash || null;
  }

  async consentExpiry(
    sessionId: string,
  ): Promise<{ state: SessionState; expiresAt: Date | null }> {
    const session = await this.#request<{
      status: string;
      access?: { valid_until?: string | null } | null;
    }>("GET", `/sessions/${encodeURIComponent(sessionId)}`);
    const validUntil = session.access?.valid_until;
    return {
      state: SESSION_STATES[session.status] ?? "revoked",
      expiresAt: validUntil ? new Date(validUntil) : null,
    };
  }

  async fetchBalances(accountUid: string, psu?: PsuHeaders): Promise<Balance[]> {
    const body = await this.#request<{ balances: EbBalance[] }>(
      "GET",
      `/accounts/${encodeURIComponent(accountUid)}/balances`,
      undefined,
      psu,
    );
    return body.balances.map(toBalance);
  }

  async accountIban(accountUid: string, psu?: PsuHeaders): Promise<string | null> {
    const body = await this.#request<EbAccount>(
      "GET",
      `/accounts/${encodeURIComponent(accountUid)}/details`,
      undefined,
      psu,
    );
    return body.account_id?.iban?.trim() || null;
  }

  async fetchTransactions(
    accountUid: string,
    query: TransactionQuery,
    psu?: PsuHeaders,
  ): Promise<BankTransaction[]> {
    const transactions: BankTransaction[] = [];
    let continuationKey: string | null = null;
    for (let page = 0; page < MAX_PAGES; page++) {
      const params = new URLSearchParams();
      if (query.since === null) {
        params.set("strategy", "longest");
      } else {
        params.set("date_from", query.since);
      }
      if (continuationKey !== null) params.set("continuation_key", continuationKey);
      const body: { transactions: EbTransaction[]; continuation_key?: string | null } = await this
        .#request(
          "GET",
          `/accounts/${encodeURIComponent(accountUid)}/transactions?${params}`,
          undefined,
          psu,
        );
      for (const raw of body.transactions) {
        const tx = toBankTransaction(raw);
        if (tx !== null) transactions.push(tx);
      }
      continuationKey = body.continuation_key ?? null;
      if (continuationKey === null) return transactions;
    }
    throw new BankProviderError("unexpected", "Too many transaction pages");
  }

  async revoke(sessionId: string): Promise<void> {
    await this.#request("DELETE", `/sessions/${encodeURIComponent(sessionId)}`);
  }

  async #authorization(): Promise<string> {
    const nowSeconds = Math.floor(this.#now().getTime() / 1000);
    if (this.#token !== null && this.#token.expiresAt - 60 > nowSeconds) {
      return this.#token.value;
    }
    this.#key ??= importRsaPrivateKey(this.#privateKeyPem);
    const value = await signJwt(
      await this.#key,
      { kid: this.#applicationId },
      {
        iss: "enablebanking.com",
        aud: "api.enablebanking.com",
        iat: nowSeconds,
        exp: nowSeconds + TOKEN_TTL_SECONDS,
      },
    );
    this.#token = { value, expiresAt: nowSeconds + TOKEN_TTL_SECONDS };
    return value;
  }

  async #request<T>(
    method: string,
    path: string,
    body?: unknown,
    psu?: PsuHeaders,
  ): Promise<T> {
    let response: Response;
    try {
      response = await this.#fetch(`${this.#baseUrl}${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${await this.#authorization()}`,
          "Content-Type": "application/json",
          ...psu,
        },
        body: body === undefined ? undefined : JSON.stringify(body),
      });
    } catch (error) {
      if (error instanceof BankProviderError) throw error;
      // Not the text of the error: it quotes the address, where the id of a
      // session may stand, and ends in the logs.
      const kind = error instanceof Error ? error.name : "error";
      throw new BankProviderError("unavailable", `Enable Banking unreachable (${kind})`);
    }
    const text = await response.text();
    let json: unknown = null;
    try {
      json = text.length === 0 ? null : JSON.parse(text);
    } catch {
      json = null;
    }
    if (!response.ok) {
      throw errorFromResponse(response.status, json as EbErrorBody | null);
    }
    return json as T;
  }
}
