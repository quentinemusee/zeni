/** Provider-independent conversions to the internal bank model. */

import type { AccountKind, Balance } from "./provider.ts";

/** Minor-unit digits of the currencies that do not use two. */
const CURRENCY_DIGITS: Record<string, number> = {
  JPY: 0,
  KRW: 0,
  ISK: 0,
  BHD: 3,
  KWD: 3,
  TND: 3,
};

/**
 * The ISO 4217 code, or null when the bank gave none or "XXX" (no currency):
 * Boursorama reports its accounts in XXX while their balances are in euros.
 */
export function knownCurrency(code: string | null | undefined): string | null {
  const upper = code?.trim().toUpperCase() ?? "";
  return /^[A-Z]{3}$/.test(upper) && upper !== "XXX" ? upper : null;
}

/**
 * The currency shared by every amount, or null when there is none or they
 * disagree: nothing is guessed.
 */
export function sharedCurrency(codes: (string | null | undefined)[]): string | null {
  const known = new Set(codes.map(knownCurrency));
  if (known.size !== 1) return null;
  return [...known][0];
}

export function currencyDigits(currency: string): number {
  return CURRENCY_DIGITS[currency] ?? 2;
}

/**
 * Parses a decimal amount string ("-12.5", "1234.56") into integer minor
 * units, without going through floating point.
 */
export function parseAmountToMinorUnits(
  amount: string,
  currency: string,
): number {
  const match = /^([+-]?)(\d+)(?:\.(\d+))?$/.exec(amount.trim());
  if (match === null) throw new Error(`Invalid amount: ${amount}`);
  const [, sign, whole, rawFraction = ""] = match;
  const digits = currencyDigits(currency);
  const extra = rawFraction.slice(digits);
  if (/[^0]/.test(extra)) {
    throw new Error(`Amount has more than ${digits} decimals: ${amount}`);
  }
  const fraction = rawFraction.slice(0, digits).padEnd(digits, "0");
  const value = Number(`${whole}${fraction}`);
  if (!Number.isSafeInteger(value)) {
    throw new Error(`Amount out of range: ${amount}`);
  }
  return sign === "-" && value !== 0 ? -value : value;
}

const CHECKING_TYPES = new Set(["CACC", "CASH", "CARD", "TRAN", "SLRY", "CISH", "COMM"]);
const SAVINGS_TYPES = new Set(["SVGS", "LLSV", "ONDP", "MOMA", "NREX", "TAXE"]);

const INVESTMENT_WORDS =
  /assurance[\s-]?vie|\bpea\b|titres|\bper\b|retraite|bourse|invest|securities/i;
const SAVINGS_WORDS =
  /livret|\bldds?\b|\blep\b|\bpel\b|\bcel\b|[ée]pargne|savings|\bcat\b|compte [àa] terme/i;

/**
 * Guesses the account kind from the ISO 20022 cash account type and the
 * product or account name. The user can correct it in the app.
 */
export function guessAccountKind(
  cashAccountType: string | null,
  ...labels: (string | null)[]
): AccountKind {
  const text = labels.filter((label) => label !== null).join(" ");
  if (INVESTMENT_WORDS.test(text)) return "investment";
  if (SAVINGS_WORDS.test(text)) return "savings";
  const type = cashAccountType?.toUpperCase() ?? "";
  if (SAVINGS_TYPES.has(type)) return "savings";
  if (CHECKING_TYPES.has(type)) return "checking";
  return "checking";
}

/** `FR7630006000011234567890189` → `FR76 •••• 0189`. */
export function maskIban(iban: string | null | undefined): string | null {
  if (!iban) return null;
  const compact = iban.replace(/\s+/g, "").toUpperCase();
  if (compact.length < 8) return null;
  return `${compact.slice(0, 4)} •••• ${compact.slice(-4)}`;
}

/**
 * Balance types by preference: the booked balance first, as shown by the
 * banking apps, then the interim and expected ones. To be confirmed per bank
 * (docs/banks.md).
 */
export const BALANCE_PRIORITY = [
  "CLBD",
  "ITBD",
  "XPCD",
  "ITAV",
  "CLAV",
  "OPBD",
  "OPAV",
  "FWAV",
  "VALU",
  "PRCD",
  "INFO",
  "OTHR",
];

/** Picks the balance to show among those a bank returns. */
export function pickBalance(balances: Balance[]): Balance | null {
  let best: Balance | null = null;
  let bestRank = Number.POSITIVE_INFINITY;
  for (const balance of balances) {
    const index = BALANCE_PRIORITY.indexOf(balance.type);
    const rank = index === -1 ? BALANCE_PRIORITY.length : index;
    if (rank < bestRank) {
      best = balance;
      bestRank = rank;
    }
  }
  return best;
}

/**
 * The expected balance (ISO 20022 XPCD: booked plus the day's and not yet
 * booked operations), shown next to [chosen]; null when the bank gives none
 * or when it is already the chosen balance.
 */
export function pickExpectedBalance(balances: Balance[], chosen: Balance | null): Balance | null {
  if (chosen?.type === "XPCD") return null;
  return balances.find((balance) => balance.type === "XPCD") ?? null;
}
