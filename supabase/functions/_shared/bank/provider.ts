/**
 * The bank data provider abstraction.
 *
 * Every provider (Enable Banking in V1) converts its responses to these
 * internal types: no provider type leaves its adapter. Amounts are integer
 * minor units, dates are ISO `YYYY-MM-DD` strings.
 */

import type { PsuHeaders } from "./psu.ts";

export type AccountKind = "checking" | "savings" | "investment";

export type TransactionStatus = "pending" | "booked";

export interface Institution {
  name: string;
  /** ISO 3166 alpha-2 country code. */
  country: string;
  logoUrl: string | null;
  /** Longest consent the bank accepts, in seconds. */
  maxConsentSeconds: number | null;
}

export interface BankAccount {
  /** Stable across sessions (identification hash). */
  ref: string;
  /** Account id in the current session, used for data calls. */
  uid: string;
  name: string;
  kind: AccountKind;
  ibanMasked: string | null;
  /**
   * Full IBAN, only passed to the database to compute the account identity
   * (an HMAC); never stored, logged or reported.
   */
  iban: string | null;
  /** Null when the bank gives none (or XXX): taken later from the amounts. */
  currency: string | null;
  /**
   * A payment card exposed as an account (cash account type CARD): kept for
   * its transactions, hidden from the accounts list and the net worth.
   */
  isCard: boolean;
  /** Raw descriptors, kept for the per-bank capability report. */
  cashAccountType: string | null;
  product: string | null;
}

export interface Authorization {
  sessionId: string;
  consentExpiresAt: Date;
  accounts: BankAccount[];
  /** The bank the session is at, null when the provider does not say. */
  institution: { name: string; country: string } | null;
}

export type SessionState = "active" | "expired" | "revoked";

export interface Balance {
  /** ISO 20022 balance type, e.g. `CLBD`. */
  type: string;
  cents: number;
  currency: string;
  /** Reference date or last change, when the bank gives one. */
  at: Date | null;
}

export interface BankTransaction {
  /** Stable bank reference, null when the bank gives none. */
  providerTxId: string | null;
  bookedAt: string;
  valueAt: string | null;
  amountCents: number;
  currency: string;
  rawLabel: string;
  counterparty: string | null;
  status: TransactionStatus;
  /** ISO 18245 merchant category code of a card payment, when given. */
  merchantCategoryCode: string | null;
  /**
   * ISO 20022 bank transaction code ("domain-family-subfamily" or
   * "family-subfamily" as the bank gives it), when given.
   */
  bankTransactionCode: string | null;
  /** The bank's own transaction code, when given. */
  proprietaryCode: string | null;
  /**
   * Paths of the fields the bank filled in ("creditor.name",
   * "remittance_information[]"...), without their values: tells which
   * fields a bank gives.
   */
  filledFields?: string[];
  /** The non-empty remittance lines, trimmed, in the bank's order. */
  remittanceLines?: string[];
}

/** A consent request that was started. */
export interface StartedAuthorization {
  /** The consent page to open. */
  url: string;
  /**
   * What the provider also says of the session this request opens
   * (`sessionMark`), and of no other; null when it gives none.
   */
  mark: string | null;
}

export interface StartAuthorizationRequest {
  institution: { name: string; country: string };
  redirectUrl: string;
  state: string;
  validUntil: Date;
}

export interface TransactionQuery {
  /** First day to fetch; null asks for the longest history available. */
  since: string | null;
}

export interface BankDataProvider {
  /** Stored in `bank_connections.provider`. */
  readonly id: string;
  listInstitutions(country: string): Promise<Institution[]>;
  startAuthorization(request: StartAuthorizationRequest): Promise<StartedAuthorization>;
  completeAuthorization(code: string): Promise<Authorization>;
  /** The mark of the request that opened a session, null without one. */
  sessionMark(sessionId: string): Promise<string | null>;
  /** Current state of a session and its consent expiry. */
  consentExpiry(
    sessionId: string,
  ): Promise<{ state: SessionState; expiresAt: Date | null }>;
  /** [psu]: headers of the present user; omitted for unattended fetches. */
  fetchBalances(accountUid: string, psu?: PsuHeaders): Promise<Balance[]>;
  fetchTransactions(
    accountUid: string,
    query: TransactionQuery,
    psu?: PsuHeaders,
  ): Promise<BankTransaction[]>;
  /** Full IBAN of an account, null when the bank gives none. */
  accountIban(accountUid: string, psu?: PsuHeaders): Promise<string | null>;
  /** Closes the session at the provider; best effort. */
  revoke(sessionId: string): Promise<void>;
}

export type BankErrorCode =
  | "session_expired"
  | "rate_limited"
  /** The bank needs more PSU headers than the request had. */
  | "psu_headers_missing"
  | "consent_rejected"
  | "invalid_request"
  | "unavailable"
  | "unexpected";

/** The only error a provider throws. */
export class BankProviderError extends Error {
  constructor(
    readonly code: BankErrorCode,
    message: string,
  ) {
    super(message);
    this.name = "BankProviderError";
  }
}
