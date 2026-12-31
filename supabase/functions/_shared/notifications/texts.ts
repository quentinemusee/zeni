/**
 * What the pushes say, in French and in English. A discreet text gives no
 * amount: it may show on a locked screen.
 */

import { currencyDigits } from "../bank/mapping.ts";
import { CATEGORY_NAMES } from "./category_names.ts";

export type Locale = "fr" | "en";

export type RequestKind =
  | "combined_view"
  | "expense_mode"
  | "expense_split"
  | "budget"
  | "provision"
  | "rule"
  | "contribution_plan"
  | "main_currency"
  | "account_merge";

interface RequestPayload {
  request_id: string;
  request_kind: RequestKind;
  /** Null for someone who left the app. */
  author_name: string | null;
}

/** `notifications.payload`, by kind. Expenses are negative. */
export interface Payloads {
  budget_threshold: {
    budget_id: string;
    /** Null for the budget of the whole month. */
    category_id: string | null;
    percent: number;
    spent_cents: number;
    budgeted_cents: number;
    currency: string;
    month: string;
  };
  consent_expiring: {
    connection_id: string;
    institution_name: string;
    expires_at: string;
    days_left: number;
  };
  change_request: RequestPayload;
  change_applied: RequestPayload;
  large_expense: {
    transaction_id: string;
    account_id: string;
    label: string;
    amount_cents: number;
    currency: string;
    booked_on: string;
  };
  new_subscription: {
    transaction_id: string;
    label: string;
    amount_cents: number;
    currency: string;
  };
  contribution_missing: {
    month: string;
    due_on: string;
    expected_cents: number;
    /** Less than expected. */
    received_cents: number;
    currency: string;
  };
  month_ended: {
    /** The first day of the budget month's key. */
    month: string;
    income_cents: number;
    spent_cents: number;
    currency: string;
  };
}

export type NotificationKind = keyof Payloads;

/** What the text of a notification depends on. */
export interface NotificationContent<K extends NotificationKind = NotificationKind> {
  kind: K;
  payload: Payloads[K];
  /** Null in a personal space. */
  space_name: string | null;
  /** The category of a budget: a default one, or the name a user gave it. */
  category_key: string | null;
  category_name: string | null;
  discreet: boolean;
}

export interface PushText {
  title: string;
  body: string;
}

type Writer = {
  [K in NotificationKind]: (notification: NotificationContent<K>) => PushText;
};

const REQUESTS: Record<RequestKind, Record<Locale, string>> = {
  combined_view: { fr: "la vue combinée", en: "the combined view" },
  expense_mode: { fr: "les dépenses communes", en: "the common expenses" },
  expense_split: { fr: "la répartition par défaut", en: "the default split" },
  budget: { fr: "un budget", en: "a budget" },
  provision: { fr: "une provision", en: "a provision" },
  rule: { fr: "une règle de catégorisation", en: "a categorization rule" },
  contribution_plan: { fr: "les contributions", en: "the contributions" },
  main_currency: { fr: "la devise principale", en: "the main currency" },
  account_merge: { fr: "les comptes communs", en: "the common accounts" },
};

const FRENCH: Writer = {
  budget_threshold: (n) => {
    const { percent, budgeted_cents, spent_cents, currency } = n.payload;
    const spent = `${formatMoney(spent_cents, currency, "fr")} dépensés`;
    const name = budgetName(n, "fr", "Toutes les dépenses");
    // Nothing available: no percentage means anything.
    if (budgeted_cents <= 0) {
      return {
        title: `${name}\u00a0: budget dépassé`,
        body: inSpace(
          n,
          n.discreet ? "Il ne restait rien ce mois-ci" : `${spent}, il ne restait rien`,
        ),
      };
    }
    return {
      title: `${name}\u00a0: ${percent}\u00a0% du budget`,
      body: inSpace(
        n,
        n.discreet
          ? "Seuil d'alerte atteint ce mois-ci"
          : `${spent} sur ${formatMoney(budgeted_cents, currency, "fr")}`,
      ),
    };
  },
  consent_expiring: ({ payload }) => {
    const days = payload.days_left;
    const when = days < 1 ? "aujourd'hui" : `dans ${days} jour${days === 1 ? "" : "s"}`;
    return {
      title: `${payload.institution_name}\u00a0: le lien expire ${when}`,
      body: "Reconnectez cette banque pour continuer à recevoir ses opérations.",
    };
  },
  change_request: (n) => ({
    title: "Votre accord est demandé",
    body: inSpace(n, `${authorName(n, "fr")} propose de modifier ${requestName(n, "fr")}`),
  }),
  change_applied: (n) => ({
    title: "Changement appliqué",
    body: inSpace(
      n,
      `${authorName(n, "fr")} a modifié ${requestName(n, "fr")}. ` +
        "Vous pouvez l'annuler depuis l'historique.",
    ),
  }),
  large_expense: (n) => ({
    title: `Grosse dépense${amountOf(n, " : ", "fr")}`,
    body: inSpace(n, `${labelOf(n, "fr")}, le ${formatDay(n.payload.booked_on, "fr")}`),
  }),
  new_subscription: (n) => ({
    title: "Nouvel abonnement détecté",
    body: inSpace(n, labelOf(n, "fr") + amountOf(n, " : ", "fr", " par mois")),
  }),
  contribution_missing: (n) => {
    const { due_on, expected_cents, received_cents, currency } = n.payload;
    const expected = formatMoney(expected_cents, currency, "fr");
    const missing = formatMoney(expected_cents - received_cents, currency, "fr");
    const day = formatDay(due_on, "fr");
    return {
      title: "Votre contribution n'est pas arrivée",
      body: inSpace(
        n,
        n.discreet
          ? `Elle était attendue le ${day}`
          : received_cents === 0
          ? `${expected} attendus le ${day}`
          : `Il manque ${missing} sur les ${expected} attendus le ${day}`,
      ),
    };
  },
  month_ended: (n) => {
    const { month, income_cents, spent_cents, currency } = n.payload;
    const spent = `${formatMoney(Math.max(0, spent_cents), currency, "fr")} dépensés`;
    const name = monthName(month, "fr");
    return {
      title: `${name.charAt(0).toUpperCase()}${name.slice(1)} est terminé`,
      body: inSpace(
        n,
        n.discreet
          ? "Voyez comment le mois s'est passé"
          : comparesIncome(n)
          ? `${spent} sur ${formatMoney(income_cents, currency, "fr")} reçus`
          : spent,
      ),
    };
  },
};

const ENGLISH: Writer = {
  budget_threshold: (n) => {
    const { percent, budgeted_cents, spent_cents, currency } = n.payload;
    const spent = `${formatMoney(spent_cents, currency, "en")} spent`;
    const name = budgetName(n, "en", "All spending");
    if (budgeted_cents <= 0) {
      return {
        title: `${name}: over budget`,
        body: inSpace(n, n.discreet ? "Nothing was left this month" : `${spent}, nothing was left`),
      };
    }
    return {
      title: `${name}: ${percent}% of the budget`,
      body: inSpace(
        n,
        n.discreet
          ? "Alert threshold reached this month"
          : `${spent} out of ${formatMoney(budgeted_cents, currency, "en")}`,
      ),
    };
  },
  consent_expiring: ({ payload }) => {
    const days = payload.days_left;
    const when = days < 1 ? "today" : `in ${days} day${days === 1 ? "" : "s"}`;
    return {
      title: `${payload.institution_name}: the link expires ${when}`,
      body: "Reconnect this bank to keep receiving its transactions.",
    };
  },
  change_request: (n) => ({
    title: "Your approval is needed",
    body: inSpace(n, `${authorName(n, "en")} wants to change ${requestName(n, "en")}`),
  }),
  change_applied: (n) => ({
    title: "Change applied",
    body: inSpace(
      n,
      `${authorName(n, "en")} changed ${requestName(n, "en")}. You can undo it from the history.`,
    ),
  }),
  large_expense: (n) => ({
    title: `Large expense${amountOf(n, ": ", "en")}`,
    body: inSpace(n, `${labelOf(n, "en")}, ${formatDay(n.payload.booked_on, "en")}`),
  }),
  new_subscription: (n) => ({
    title: "New subscription detected",
    body: inSpace(n, labelOf(n, "en") + amountOf(n, ": ", "en", " per month")),
  }),
  contribution_missing: (n) => {
    const { due_on, expected_cents, received_cents, currency } = n.payload;
    const expected = formatMoney(expected_cents, currency, "en");
    const missing = formatMoney(expected_cents - received_cents, currency, "en");
    const day = formatDay(due_on, "en");
    return {
      title: "Your contribution has not arrived",
      body: inSpace(
        n,
        n.discreet
          ? `It was expected on ${day}`
          : received_cents === 0
          ? `${expected} expected on ${day}`
          : `${missing} missing out of ${expected} expected on ${day}`,
      ),
    };
  },
  month_ended: (n) => {
    const { month, income_cents, spent_cents, currency } = n.payload;
    const spent = `${formatMoney(Math.max(0, spent_cents), currency, "en")} spent`;
    return {
      title: `${monthName(month, "en")} is over`,
      body: inSpace(
        n,
        n.discreet
          ? "See how the month went"
          : comparesIncome(n)
          ? `${spent} out of ${formatMoney(income_cents, currency, "en")} received`
          : spent,
      ),
    };
  },
};

const WRITERS: Record<Locale, Writer> = { fr: FRENCH, en: ENGLISH };

export function pushText<K extends NotificationKind>(
  notification: NotificationContent<K>,
  locale: Locale,
): PushText {
  return WRITERS[locale][notification.kind](notification);
}

/** Says which shared space a text is about. */
function inSpace(notification: NotificationContent, text: string): string {
  return notification.space_name === null ? text : `${short(notification.space_name)} · ${text}`;
}

/** What comes into a shared space is mostly what its members pay. */
function comparesIncome(
  { payload, space_name }: NotificationContent<"month_ended">,
): boolean {
  return space_name === null && payload.income_cents > 0;
}

function budgetName(
  notification: NotificationContent<"budget_threshold">,
  locale: Locale,
  wholeMonth: string,
): string {
  if (notification.payload.category_id === null) return wholeMonth;
  // A renamed category keeps its key.
  const key = notification.category_key;
  const name = notification.category_name;
  return (name === null ? null : short(name)) ??
    (key === null ? null : CATEGORY_NAMES[key]?.[locale]) ?? "Budget";
}

function authorName(
  { payload }: NotificationContent<"change_request" | "change_applied">,
  locale: Locale,
): string {
  const name = payload.author_name;
  return name === null ? { fr: "Un ancien membre", en: "A former member" }[locale] : short(name);
}

function requestName(
  { payload }: NotificationContent<"change_request" | "change_applied">,
  locale: Locale,
): string {
  return REQUESTS[payload.request_kind][locale];
}

function amountOf(
  { payload, discreet }: NotificationContent<"large_expense" | "new_subscription">,
  before: string,
  locale: Locale,
  after = "",
): string {
  if (discreet) return "";
  return before + formatMoney(payload.amount_cents, payload.currency, locale) + after;
}

const LABEL_LENGTH = 60;

/** What the app lets a member, a space or a category be called. */
const NAME_LENGTH = 50;

/**
 * A name a member chose, on one line and no longer than the app allows:
 * whatever the database holds, it does not push the rest of the text away.
 */
function short(name: string): string {
  // deno-lint-ignore no-control-regex
  const line = name.replace(/[\s\u0000-\u001f\u007f]+/g, " ").trim();
  return line.length <= NAME_LENGTH ? line : `${line.slice(0, NAME_LENGTH - 1).trimEnd()}…`;
}

/** An amount in a bank label: "45,90", "1 234.56 EUR", "50€". */
const AMOUNT =
  /\d[\d\s.,]*(?:[.,]\d{2}(?!\d)(?:\s?(?:[€$£]|[A-Z]{3}\b))?|\s?(?:[€$£]|(?:EUR|USD|GBP|CHF)\b))/g;

function labelOf(
  { payload, discreet }: NotificationContent<"large_expense" | "new_subscription">,
  locale: Locale,
): string {
  const label = (discreet ? payload.label.replace(AMOUNT, " ") : payload.label)
    .replace(/\s+/g, " ").trim();
  if (label === "") return { fr: "Opération", en: "Transaction" }[locale];
  return label.length <= LABEL_LENGTH ? label : `${label.slice(0, LABEL_LENGTH - 1).trimEnd()}…`;
}

const SYMBOLS: Record<string, string> = { EUR: "€", USD: "$", GBP: "£", JPY: "¥" };

/**
 * An amount without its sign: the texts say what it is. Written here rather
 * than by `Intl`, whose languages depend on the runtime.
 */
export function formatMoney(cents: number, currency: string, locale: Locale): string {
  const digits = currencyDigits(currency);
  const number = String(Math.abs(cents)).padStart(digits + 1, "0");
  const split = number.length - digits;
  const whole = number.slice(0, split)
    .replace(/\B(?=(?:\d{3})+$)/g, locale === "fr" ? "\u202f" : ",");
  const amount = digits === 0 ? whole : whole + (locale === "fr" ? "," : ".") + number.slice(split);
  const symbol = SYMBOLS[currency];
  if (locale === "fr") return `${amount}\u00a0${symbol ?? currency}`;
  return symbol === undefined ? `${currency}\u00a0${amount}` : symbol + amount;
}

const MONTHS: Record<Locale, string[]> = {
  fr: [
    "janvier",
    "février",
    "mars",
    "avril",
    "mai",
    "juin",
    "juillet",
    "août",
    "septembre",
    "octobre",
    "novembre",
    "décembre",
  ],
  en: [
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
  ],
};

function monthName(isoDate: string, locale: Locale): string {
  return MONTHS[locale][Number(isoDate.split("-")[1]) - 1];
}

/** "2026-12-24" as "24 décembre" or "December 24". */
function formatDay(isoDate: string, locale: Locale): string {
  const day = Number(isoDate.split("-")[2]);
  const name = monthName(isoDate, locale);
  return locale === "fr" ? `${day === 1 ? "1er" : day} ${name}` : `${name} ${day}`;
}
