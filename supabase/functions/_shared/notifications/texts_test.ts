import { assertEquals, assertThrows } from "jsr:@std/assert@1";
import {
  formatMoney,
  type Locale,
  type NotificationContent,
  type NotificationKind,
  type Payloads,
  type PushText,
  pushText,
  type RequestKind,
} from "./texts.ts";

const PAYLOADS: Payloads = {
  budget_threshold: {
    budget_id: "budget-1",
    category_id: "category-1",
    percent: 80,
    spent_cents: 41250,
    budgeted_cents: 50000,
    currency: "EUR",
    month: "2026-12-01",
  },
  consent_expiring: {
    connection_id: "connection-1",
    institution_name: "BoursoBank",
    expires_at: "2026-12-29T10:00:00Z",
    days_left: 3,
  },
  change_request: { request_id: "request-1", request_kind: "budget", author_name: "Emily" },
  change_applied: { request_id: "request-1", request_kind: "rule", author_name: "Emily" },
  large_expense: {
    transaction_id: "transaction-1",
    account_id: "account-1",
    label: "CARREFOUR",
    amount_cents: -32000,
    currency: "EUR",
    booked_on: "2026-12-24",
  },
  new_subscription: {
    transaction_id: "transaction-2",
    label: "NETFLIX",
    amount_cents: -1349,
    currency: "EUR",
  },
  contribution_missing: {
    month: "2026-12-01",
    due_on: "2026-12-05",
    expected_cents: 60000,
    received_cents: 0,
    currency: "EUR",
  },
  month_ended: {
    month: "2026-08-01",
    income_cents: 245000,
    spent_cents: 184235,
    currency: "EUR",
  },
};

function content<K extends NotificationKind>(
  kind: K,
  payload: Partial<Payloads[K]> = {},
  overrides: Partial<NotificationContent<K>> = {},
): NotificationContent<K> {
  return {
    kind,
    payload: { ...PAYLOADS[kind], ...payload },
    space_name: null,
    category_key: kind === "budget_threshold" ? "groceries" : null,
    category_name: null,
    discreet: false,
    ...overrides,
  };
}

/** Every kind in a language: the text, then the discreet one. */
const EXPECTED: Record<Locale, Record<NotificationKind, [PushText, PushText]>> = {
  fr: {
    budget_threshold: [
      {
        title: "Courses\u00a0: 80\u00a0% du budget",
        body: "Maison · 412,50\u00a0€ dépensés sur 500,00\u00a0€",
      },
      {
        title: "Courses\u00a0: 80\u00a0% du budget",
        body: "Maison · Seuil d'alerte atteint ce mois-ci",
      },
    ],
    consent_expiring: same({
      title: "BoursoBank\u00a0: le lien expire dans 3 jours",
      body: "Reconnectez cette banque pour continuer à recevoir ses opérations.",
    }),
    change_request: same({
      title: "Votre accord est demandé",
      body: "Maison · Emily propose de modifier un budget",
    }),
    change_applied: same({
      title: "Changement appliqué",
      body: "Maison · Emily a modifié une règle de catégorisation. " +
        "Vous pouvez l'annuler depuis l'historique.",
    }),
    large_expense: [
      { title: "Grosse dépense : 320,00\u00a0€", body: "Maison · CARREFOUR, le 24 décembre" },
      { title: "Grosse dépense", body: "Maison · CARREFOUR, le 24 décembre" },
    ],
    new_subscription: [
      { title: "Nouvel abonnement détecté", body: "Maison · NETFLIX : 13,49\u00a0€ par mois" },
      { title: "Nouvel abonnement détecté", body: "Maison · NETFLIX" },
    ],
    contribution_missing: [
      {
        title: "Votre contribution n'est pas arrivée",
        body: "Maison · 600,00\u00a0€ attendus le 5 décembre",
      },
      {
        title: "Votre contribution n'est pas arrivée",
        body: "Maison · Elle était attendue le 5 décembre",
      },
    ],
    month_ended: [
      { title: "Août est terminé", body: "Maison · 1\u202f842,35\u00a0€ dépensés" },
      { title: "Août est terminé", body: "Maison · Voyez comment le mois s'est passé" },
    ],
  },
  en: {
    budget_threshold: [
      { title: "Groceries: 80% of the budget", body: "Maison · €412.50 spent out of €500.00" },
      {
        title: "Groceries: 80% of the budget",
        body: "Maison · Alert threshold reached this month",
      },
    ],
    consent_expiring: same({
      title: "BoursoBank: the link expires in 3 days",
      body: "Reconnect this bank to keep receiving its transactions.",
    }),
    change_request: same({
      title: "Your approval is needed",
      body: "Maison · Emily wants to change a budget",
    }),
    change_applied: same({
      title: "Change applied",
      body: "Maison · Emily changed a categorization rule. You can undo it from the history.",
    }),
    large_expense: [
      { title: "Large expense: €320.00", body: "Maison · CARREFOUR, December 24" },
      { title: "Large expense", body: "Maison · CARREFOUR, December 24" },
    ],
    new_subscription: [
      { title: "New subscription detected", body: "Maison · NETFLIX: €13.49 per month" },
      { title: "New subscription detected", body: "Maison · NETFLIX" },
    ],
    contribution_missing: [
      {
        title: "Your contribution has not arrived",
        body: "Maison · €600.00 expected on December 5",
      },
      {
        title: "Your contribution has not arrived",
        body: "Maison · It was expected on December 5",
      },
    ],
    month_ended: [
      { title: "August is over", body: "Maison · €1,842.35 spent" },
      { title: "August is over", body: "Maison · See how the month went" },
    ],
  },
};

function same(text: PushText): [PushText, PushText] {
  return [text, text];
}

for (const locale of ["fr", "en"] as const) {
  for (const kind of Object.keys(PAYLOADS) as NotificationKind[]) {
    // A consent is not about a space.
    const space_name = kind === "consent_expiring" ? null : "Maison";
    for (const discreet of [false, true]) {
      Deno.test(`${kind} in ${locale}${discreet ? ", discreet" : ""}`, () => {
        const text = pushText(content(kind, {}, { space_name, discreet }), locale);
        assertEquals(text, EXPECTED[locale][kind][discreet ? 1 : 0]);
        if (discreet) assertEquals(/\d[.,]\d/.test(text.title + text.body), false);
      });
    }
  }
}

Deno.test("a personal space is not named", () => {
  assertEquals(
    pushText(content("large_expense"), "fr").body,
    "CARREFOUR, le 24 décembre",
  );
});

Deno.test("a budget is named after its category, as the user calls it", () => {
  const title = (overrides: Partial<NotificationContent<"budget_threshold">>) =>
    pushText(content("budget_threshold", {}, overrides), "en").title;
  assertEquals(title({ category_name: "Food & co" }), "Food & co: 80% of the budget");
  assertEquals(
    title({ category_key: null, category_name: "Chat" }),
    "Chat: 80% of the budget",
  );
  assertEquals(title({ category_key: "unknown" }), "Budget: 80% of the budget");
});

Deno.test("the budget of the whole month is named as in the app", () => {
  const whole = content("budget_threshold", { category_id: null }, { category_key: null });
  assertEquals(pushText(whole, "fr").title, "Toutes les dépenses\u00a0: 80\u00a0% du budget");
  assertEquals(pushText(whole, "en").title, "All spending: 80% of the budget");
});

Deno.test("a budget with nothing available gives no percentage", () => {
  const spent = { percent: 100, spent_cents: 1200, budgeted_cents: -3000 };
  assertEquals(pushText(content("budget_threshold", spent), "fr"), {
    title: "Courses\u00a0: budget dépassé",
    body: "12,00\u00a0€ dépensés, il ne restait rien",
  });
  assertEquals(pushText(content("budget_threshold", spent, { discreet: true }), "fr"), {
    title: "Courses\u00a0: budget dépassé",
    body: "Il ne restait rien ce mois-ci",
  });
  assertEquals(pushText(content("budget_threshold", spent), "en"), {
    title: "Groceries: over budget",
    body: "€12.00 spent, nothing was left",
  });
  assertEquals(pushText(content("budget_threshold", spent, { discreet: true }), "en"), {
    title: "Groceries: over budget",
    body: "Nothing was left this month",
  });
});

Deno.test("the days left are counted in words", () => {
  const title = (days_left: number, locale: Locale) =>
    pushText(content("consent_expiring", { days_left }), locale).title;
  assertEquals(title(1, "fr"), "BoursoBank\u00a0: le lien expire dans 1 jour");
  assertEquals(title(1, "en"), "BoursoBank: the link expires in 1 day");
  assertEquals(title(0, "fr"), "BoursoBank\u00a0: le lien expire aujourd'hui");
  assertEquals(title(0, "en"), "BoursoBank: the link expires today");
});

Deno.test("a contribution paid in part tells what is missing", () => {
  const partly = content("contribution_missing", { received_cents: 45000 });
  assertEquals(
    pushText(partly, "fr").body,
    "Il manque 150,00\u00a0€ sur les 600,00\u00a0€ attendus le 5 décembre",
  );
  assertEquals(
    pushText(partly, "en").body,
    "€150.00 missing out of €600.00 expected on December 5",
  );
});

Deno.test("a month of one's own compares what went out with what came in", () => {
  const body = (payload: Partial<Payloads["month_ended"]>, locale: Locale) =>
    pushText(content("month_ended", payload), locale).body;
  assertEquals(
    body({}, "fr"),
    "1\u202f842,35\u00a0€ dépensés sur 2\u202f450,00\u00a0€ reçus",
  );
  assertEquals(body({}, "en"), "€1,842.35 spent out of €2,450.00 received");
  assertEquals(body({ income_cents: 0 }, "en"), "€1,842.35 spent");
  // Refunds only.
  assertEquals(body({ spent_cents: -500, income_cents: 0 }, "en"), "€0.00 spent");
});

Deno.test("every kind of request has a name, whoever asked", () => {
  const body = (request_kind: RequestKind, locale: Locale) =>
    pushText(content("change_request", { request_kind, author_name: null }), locale).body;
  const kinds: RequestKind[] = [
    "combined_view",
    "expense_mode",
    "expense_split",
    "budget",
    "provision",
    "rule",
    "contribution_plan",
    "main_currency",
    "account_merge",
  ];
  assertEquals(kinds.map((kind) => body(kind, "fr")), [
    "Un ancien membre propose de modifier la vue combinée",
    "Un ancien membre propose de modifier les dépenses communes",
    "Un ancien membre propose de modifier la répartition par défaut",
    "Un ancien membre propose de modifier un budget",
    "Un ancien membre propose de modifier une provision",
    "Un ancien membre propose de modifier une règle de catégorisation",
    "Un ancien membre propose de modifier les contributions",
    "Un ancien membre propose de modifier la devise principale",
    "Un ancien membre propose de modifier les comptes communs",
  ]);
  assertEquals(kinds.map((kind) => body(kind, "en")), [
    "A former member wants to change the combined view",
    "A former member wants to change the common expenses",
    "A former member wants to change the default split",
    "A former member wants to change a budget",
    "A former member wants to change a provision",
    "A former member wants to change a categorization rule",
    "A former member wants to change the contributions",
    "A former member wants to change the main currency",
    "A former member wants to change the common accounts",
  ]);
  assertThrows(() => body("unknown" as RequestKind, "fr"));
});

Deno.test("a discreet text drops the amounts banks write in labels", () => {
  const label = (label: string, discreet = true) =>
    pushText(content("new_subscription", { label, amount_cents: -100 }, { discreet }), "en").body;
  assertEquals(label("CB AMAZON 45,00 USD 1 EURO = 1,08"), "CB AMAZON 1 EURO =");
  assertEquals(label("VIR 1 234,56 EUR LOYER"), "VIR LOYER");
  assertEquals(label("RETRAIT 100 EUR PARIS 12"), "RETRAIT PARIS 12");
  assertEquals(label("CARTE 24/12 FNAC 50€"), "CARTE 24/12 FNAC");
  assertEquals(label("PRLV 12.50"), "PRLV");
  assertEquals(label("12,50 EUR"), "Transaction");
  assertEquals(label("PRLV 12.50", false), "PRLV 12.50: €1.00 per month");
});

Deno.test("a long label is cut", () => {
  const body = pushText(
    content("new_subscription", { label: `SEPA  ${"X".repeat(80)}` }, { discreet: true }),
    "fr",
  ).body;
  assertEquals(body, `SEPA ${"X".repeat(54)}…`);
  assertEquals(body.length, 60);
});

Deno.test("days are written in words", () => {
  const body = (booked_on: string, locale: Locale) =>
    pushText(content("large_expense", { booked_on }), locale).body;
  assertEquals(body("2026-08-01", "fr"), "CARREFOUR, le 1er août");
  assertEquals(body("2026-08-01", "en"), "CARREFOUR, August 1");
  assertEquals(body("2026-01-31", "fr"), "CARREFOUR, le 31 janvier");
});

Deno.test("amounts follow the language and the currency", () => {
  assertEquals(formatMoney(-123456789, "EUR", "fr"), "1\u202f234\u202f567,89\u00a0€");
  assertEquals(formatMoney(-123456789, "EUR", "en"), "€1,234,567.89");
  assertEquals(formatMoney(5, "EUR", "fr"), "0,05\u00a0€");
  assertEquals(formatMoney(100000, "USD", "fr"), "1\u202f000,00\u00a0$");
  assertEquals(formatMoney(1500, "JPY", "fr"), "1\u202f500\u00a0¥");
  assertEquals(formatMoney(1500, "JPY", "en"), "¥1,500");
  assertEquals(formatMoney(1234, "CHF", "fr"), "12,34\u00a0CHF");
  assertEquals(formatMoney(1234, "CHF", "en"), "CHF\u00a012.34");
  assertEquals(formatMoney(1234567, "TND", "en"), "TND\u00a01,234.567");
});

Deno.test("a name a member chose stays short and on one line", () => {
  const long = `Bank alert\ncall 0123456789 ${"x".repeat(200)}`;
  const request = pushText(
    {
      ...content("change_request", { author_name: long }),
      space_name: long,
    },
    "en",
  );
  assertEquals(request.body.includes("\n"), false);
  assertEquals(request.body.includes("wants to change"), true);
  assertEquals(request.body.length < 150, true);
  const budget = pushText({ ...content("budget_threshold"), category_name: long }, "en");
  assertEquals(`${budget.title} ${budget.body}`.includes("\n"), false);
  assertEquals(`${budget.title} ${budget.body}`.length < 200, true);
});
