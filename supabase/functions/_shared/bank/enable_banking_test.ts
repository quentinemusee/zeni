import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import {
  EnableBankingProvider,
  errorFromResponse,
  filledPaths,
  joinCode,
  merchantCategoryCode,
  toBankAccount,
  toBankTransaction,
} from "./enable_banking.ts";
import { BankProviderError, type SessionState } from "./provider.ts";

const keyPair = await crypto.subtle.generateKey(
  {
    name: "RSASSA-PKCS1-v1_5",
    modulusLength: 2048,
    publicExponent: Uint8Array.of(1, 0, 1),
    hash: "SHA-256",
  },
  true,
  ["sign", "verify"],
);
const pem = `-----BEGIN PRIVATE KEY-----\n${
  btoa(String.fromCharCode(
    ...new Uint8Array(await crypto.subtle.exportKey("pkcs8", keyPair.privateKey)),
  ))
}\n-----END PRIVATE KEY-----`;

interface Call {
  method: string;
  url: string;
  body: unknown;
  authorization: string | null;
  psuIp: string | null;
}

function fakeApi(routes: Record<string, (url: URL) => { status?: number; body: unknown }>) {
  const calls: Call[] = [];
  const fetchFn = (input: string | URL | Request, init?: RequestInit) => {
    const url = new URL(String(input));
    const method = init?.method ?? "GET";
    calls.push({
      method,
      url: url.toString(),
      body: init?.body ? JSON.parse(String(init.body)) : undefined,
      authorization: new Headers(init?.headers).get("Authorization"),
      psuIp: new Headers(init?.headers).get("Psu-Ip-Address"),
    });
    const route = routes[`${method} ${url.pathname}`];
    if (!route) return Promise.resolve(new Response("{}", { status: 404 }));
    const { status = 200, body } = route(url);
    return Promise.resolve(new Response(JSON.stringify(body), { status }));
  };
  const provider = new EnableBankingProvider({
    applicationId: "app-123",
    privateKeyPem: pem,
    fetch: fetchFn as typeof fetch,
    now: () => new Date("2026-12-12T10:00:00Z"),
  });
  return { provider, calls };
}

function decodePayload(authorization: string): Record<string, unknown> {
  const [header, payload] = authorization.replace("Bearer ", "").split(".");
  const decode = (part: string) =>
    JSON.parse(
      atob(part.replace(/-/g, "+").replace(/_/g, "/") + "==".slice(0, (4 - part.length % 4) % 4)),
    );
  return { header: decode(header), payload: decode(payload) };
}

Deno.test("requests carry a signed application JWT, reused across calls", async () => {
  const { provider, calls } = fakeApi({
    "GET /aspsps": () => ({
      body: {
        aspsps: [{
          name: "Boursorama",
          country: "FR",
          logo: "https://logo",
          maximum_consent_validity: 15552000,
        }],
      },
    }),
  });
  const institutions = await provider.listInstitutions("FR");
  await provider.listInstitutions("FR");
  assertEquals(institutions, [{
    name: "Boursorama",
    country: "FR",
    logoUrl: "https://logo",
    maxConsentSeconds: 15552000,
  }]);
  assertEquals(new URL(calls[0].url).searchParams.get("country"), "FR");
  const decoded = decodePayload(calls[0].authorization!);
  assertEquals(decoded.header, { typ: "JWT", alg: "RS256", kid: "app-123" });
  const iat = Date.parse("2026-12-12T10:00:00Z") / 1000;
  assertEquals(decoded.payload, {
    iss: "enablebanking.com",
    aud: "api.enablebanking.com",
    iat,
    exp: iat + 3600,
  });
  assertEquals(calls[1].authorization, calls[0].authorization);
});

Deno.test("startAuthorization sends the consent request", async () => {
  const { provider, calls } = fakeApi({
    "POST /auth": () => ({
      body: { url: "https://bank/consent", authorization_id: "a", psu_id_hash: "hash-1" },
    }),
  });
  const started = await provider.startAuthorization({
    institution: { name: "BNP Paribas", country: "FR" },
    redirectUrl: "https://zeni.example/bank/return",
    state: "state-1",
    validUntil: new Date("2027-06-10T10:00:00Z"),
  });
  assertEquals(started, { url: "https://bank/consent", mark: "hash-1" });
  assertEquals(calls[0].body, {
    access: { valid_until: "2027-06-10T10:00:00.000Z" },
    aspsp: { name: "BNP Paribas", country: "FR" },
    state: "state-1",
    redirect_url: "https://zeni.example/bank/return",
    psu_type: "personal",
    psu_id: "state-1",
  });
});

Deno.test("sessionMark reads the hash of the request that opened a session", async () => {
  let hash: string | undefined = "hash-1";
  const { provider } = fakeApi({
    "GET /sessions/sess-1": () => ({ body: { status: "AUTHORIZED", psu_id_hash: hash } }),
  });
  assertEquals(await provider.sessionMark("sess-1"), "hash-1");
  hash = undefined;
  assertEquals(await provider.sessionMark("sess-1"), null);
});

Deno.test("completeAuthorization maps the session and its accounts", async () => {
  const { provider } = fakeApi({
    "POST /sessions": () => ({
      body: {
        session_id: "sess-1",
        access: { valid_until: "2027-06-10T10:00:00Z" },
        accounts: [
          {
            uid: "uid-1",
            identification_hash: "hash-1",
            account_id: { iban: "FR7630006000011234567890189" },
            name: "M. DUPONT",
            product: "Compte de dépôt",
            cash_account_type: "CACC",
            currency: "EUR",
          },
          { uid: "uid-2", product: "LIVRET A", cash_account_type: "CACC" },
        ],
      },
    }),
  });
  const authorization = await provider.completeAuthorization("code-1");
  assertEquals(authorization.sessionId, "sess-1");
  assertEquals(authorization.consentExpiresAt, new Date("2027-06-10T10:00:00Z"));
  assertEquals(authorization.accounts, [
    {
      ref: "hash-1",
      uid: "uid-1",
      name: "M. DUPONT",
      kind: "checking",
      ibanMasked: "FR76 •••• 0189",
      iban: "FR7630006000011234567890189",
      currency: "EUR",
      isCard: false,
      cashAccountType: "CACC",
      product: "Compte de dépôt",
    },
    {
      ref: "uid-2",
      uid: "uid-2",
      name: "LIVRET A",
      kind: "savings",
      ibanMasked: null,
      iban: null,
      currency: null,
      isCard: false,
      cashAccountType: "CACC",
      product: "LIVRET A",
    },
  ]);
});

Deno.test("toBankAccount falls back to a generic name", () => {
  assertEquals(toBankAccount({ uid: "u" }).name, "Account");
  assertEquals(toBankAccount({ uid: "u", currency: "XXX" }).currency, null);
  assertEquals(toBankAccount({ uid: "u" }).currency, null);
});

Deno.test("toBankAccount flags payment cards exposed as accounts", () => {
  assertEquals(toBankAccount({ uid: "u", cash_account_type: "CARD" }).isCard, true);
  assertEquals(toBankAccount({ uid: "u", cash_account_type: "CACC" }).isCard, false);
  assertEquals(toBankAccount({ uid: "u" }).isCard, false);
  assertEquals(toBankAccount({ uid: "u", name: " ", details: "Details" }).name, "Details");
});

Deno.test("consentExpiry maps session states", async () => {
  for (
    const [status, state] of [
      ["AUTHORIZED", "active"],
      ["EXPIRED", "expired"],
      ["REVOKED", "revoked"],
      ["SOMETHING_NEW", "revoked"],
    ] as [string, SessionState][]
  ) {
    const { provider } = fakeApi({
      "GET /sessions/sess-1": () => ({
        body: { status, access: { valid_until: "2027-01-01T00:00:00Z" } },
      }),
    });
    assertEquals(await provider.consentExpiry("sess-1"), {
      state,
      expiresAt: new Date("2027-01-01T00:00:00Z"),
    });
  }
  const { provider } = fakeApi({
    "GET /sessions/s": () => ({ body: { status: "AUTHORIZED" } }),
  });
  assertEquals((await provider.consentExpiry("s")).expiresAt, null);
});

Deno.test("accountIban reads the account details", async () => {
  const { provider } = fakeApi({
    "GET /accounts/uid-1/details": () => ({
      body: { uid: "uid-1", account_id: { iban: " FR7630006000011234567890189 " } },
    }),
    "GET /accounts/uid-2/details": () => ({ body: { uid: "uid-2" } }),
  });
  assertEquals(await provider.accountIban("uid-1"), "FR7630006000011234567890189");
  assertEquals(await provider.accountIban("uid-2"), null);
});

Deno.test("fetchBalances converts amounts to cents", async () => {
  const { provider } = fakeApi({
    "GET /accounts/uid-1/balances": () => ({
      body: {
        balances: [
          {
            name: "Booked",
            balance_amount: { amount: "1234.56", currency: "EUR" },
            balance_type: "CLBD",
            reference_date: "2026-12-11",
          },
          {
            name: "Available",
            balance_amount: { amount: "-20.00", currency: "EUR" },
            balance_type: "ITAV",
            last_change_date_time: "2026-12-12T08:00:00Z",
          },
          {
            name: "Other",
            balance_amount: { amount: "1", currency: "EUR" },
            balance_type: "OTHR",
          },
        ],
      },
    }),
  });
  assertEquals(await provider.fetchBalances("uid-1"), [
    { type: "CLBD", cents: 123456, currency: "EUR", at: new Date("2026-12-11") },
    { type: "ITAV", cents: -2000, currency: "EUR", at: new Date("2026-12-12T08:00:00Z") },
    { type: "OTHR", cents: 100, currency: "EUR", at: null },
  ]);
});

Deno.test("fetchTransactions follows continuation keys", async () => {
  const { provider, calls } = fakeApi({
    "GET /accounts/uid-1/transactions": (url) => {
      const key = url.searchParams.get("continuation_key");
      return {
        body: key === null
          ? {
            transactions: [{
              entry_reference: "ref-1",
              transaction_amount: { amount: "12.50", currency: "EUR" },
              credit_debit_indicator: "DBIT",
              status: "BOOK",
              booking_date: "2026-12-01",
              value_date: "2026-12-02",
              remittance_information: ["CB CAFE ", " PARIS"],
              creditor: { name: "Cafe" },
              merchant_category_code: "5812",
              bank_transaction_code: { code: "CCRD", sub_code: "POSD" },
              proprietary_bank_transaction_code: { code: " 12 " },
            }],
            continuation_key: "next",
          }
          : {
            transactions: [{
              transaction_amount: { amount: "2500", currency: "EUR" },
              credit_debit_indicator: "CRDT",
              status: "PDNG",
              transaction_date: "2026-12-10",
              debtor: { name: "Employer" },
            }],
            continuation_key: null,
          },
      };
    },
  });
  const transactions = await provider.fetchTransactions("uid-1", { since: null });
  assertEquals(transactions, [
    {
      providerTxId: "ref-1",
      bookedAt: "2026-12-01",
      valueAt: "2026-12-02",
      amountCents: -1250,
      currency: "EUR",
      rawLabel: "CB CAFE PARIS",
      counterparty: "Cafe",
      status: "booked",
      merchantCategoryCode: "5812",
      bankTransactionCode: "CCRD-POSD",
      proprietaryCode: "12",
      filledFields: [
        "bank_transaction_code.code",
        "bank_transaction_code.sub_code",
        "booking_date",
        "credit_debit_indicator",
        "creditor.name",
        "entry_reference",
        "merchant_category_code",
        "proprietary_bank_transaction_code.code",
        "remittance_information[]",
        "status",
        "transaction_amount.amount",
        "transaction_amount.currency",
        "value_date",
      ],
      remittanceLines: ["CB CAFE", "PARIS"],
    },
    {
      providerTxId: null,
      bookedAt: "2026-12-10",
      valueAt: null,
      amountCents: 250000,
      currency: "EUR",
      rawLabel: "Employer",
      counterparty: "Employer",
      status: "pending",
      merchantCategoryCode: null,
      bankTransactionCode: null,
      proprietaryCode: null,
      filledFields: [
        "credit_debit_indicator",
        "debtor.name",
        "status",
        "transaction_amount.amount",
        "transaction_amount.currency",
        "transaction_date",
      ],
      remittanceLines: [],
    },
  ]);
  assertEquals(new URL(calls[0].url).searchParams.get("strategy"), "longest");
  assertEquals(new URL(calls[1].url).searchParams.get("continuation_key"), "next");

  await provider.fetchTransactions("uid-1", { since: "2026-11-20" });
  const incremental = new URL(calls[2].url).searchParams;
  assertEquals(incremental.get("date_from"), "2026-11-20");
  assertEquals(incremental.get("strategy"), null);
});

Deno.test("fetchTransactions stops runaway pagination", async () => {
  const { provider } = fakeApi({
    "GET /accounts/u/transactions": () => ({
      body: { transactions: [], continuation_key: "again" },
    }),
  });
  await assertRejects(
    () => provider.fetchTransactions("u", { since: null }),
    BankProviderError,
  );
});

Deno.test("toBankTransaction drops cancelled and undated transactions", () => {
  const base = {
    transaction_amount: { amount: "1.00", currency: "EUR" },
    credit_debit_indicator: "DBIT",
    booking_date: "2026-12-01",
  };
  assertEquals(toBankTransaction({ ...base, status: "CNCL" }), null);
  assertEquals(toBankTransaction({ ...base, status: "RJCT" }), null);
  assertEquals(
    toBankTransaction({ ...base, status: "BOOK", booking_date: null }),
    null,
  );
  assertEquals(toBankTransaction({ ...base, status: "OTHR", note: " Note " })?.rawLabel, "Note");
  assertEquals(toBankTransaction({ ...base, status: "BOOK" })?.rawLabel, "");
  assertEquals(toBankTransaction({ ...base, status: "HOLD" })?.status, "pending");
  assertEquals(
    toBankTransaction({
      ...base,
      status: "BOOK",
      transaction_amount: { amount: "-3", currency: "EUR" },
    })
      ?.amountCents,
    -300,
  );
});

Deno.test("revoke deletes the session", async () => {
  const { provider, calls } = fakeApi({
    "DELETE /sessions/sess-1": () => ({ body: { message: "OK" } }),
  });
  await provider.revoke("sess-1");
  assertEquals(calls[0].method, "DELETE");
});

Deno.test("API errors become typed provider errors", async () => {
  const { provider } = fakeApi({
    "GET /accounts/u/balances": () => ({
      status: 429,
      body: { error: "ASPSP_RATE_LIMIT_EXCEEDED" },
    }),
  });
  const error = await assertRejects(() => provider.fetchBalances("u"), BankProviderError);
  assertEquals(error.code, "rate_limited");
});

Deno.test("data fetches carry the PSU headers when given", async () => {
  const { provider, calls } = fakeApi({
    "GET /accounts/uid-1/balances": () => ({ body: { balances: [] } }),
    "GET /accounts/uid-1/transactions": () => ({ body: { transactions: [] } }),
  });
  const psu = { "Psu-Ip-Address": "203.0.113.7" };
  await provider.fetchBalances("uid-1", psu);
  await provider.fetchTransactions("uid-1", { since: null }, psu);
  await provider.fetchBalances("uid-1");
  assertEquals(calls.map((call) => call.psuIp), ["203.0.113.7", "203.0.113.7", null]);
});

Deno.test("errorFromResponse classifies errors", () => {
  const code = (status: number, error?: string) =>
    errorFromResponse(status, error === undefined ? null : { error }).code;
  assertEquals(code(401, "EXPIRED_SESSION"), "session_expired");
  assertEquals(code(422, "PSU_HEADER_NOT_PROVIDED"), "psu_headers_missing");
  assertEquals(code(400, "WRONG_AUTHORIZATION_CODE"), "consent_rejected");
  assertEquals(code(503), "unavailable");
  assertEquals(code(400, "ASPSP_ERROR"), "unavailable");
  assertEquals(code(422, "WRONG_REQUEST_PARAMETERS"), "invalid_request");
  assertEquals(code(401), "unexpected");
});

Deno.test("network failures become unavailable errors", async () => {
  const provider = new EnableBankingProvider({
    applicationId: "app",
    privateKeyPem: pem,
    fetch: (() => Promise.reject(new TypeError("offline"))) as typeof fetch,
  });
  const error = await assertRejects(() => provider.listInstitutions("FR"), BankProviderError);
  assertEquals(error.code, "unavailable");
});

Deno.test("a revoke that does not leave keeps the id of its session out of the error", async () => {
  const provider = new EnableBankingProvider({
    applicationId: "app",
    privateKeyPem: pem,
    // What Deno says, with the address of the request.
    fetch: ((input: string) =>
      Promise.reject(new TypeError(`error sending request for url (${input})`))) as typeof fetch,
  });
  const error = await assertRejects(() => provider.revoke("secret-session"), BankProviderError);
  assertEquals(error.code, "unavailable");
  assertEquals(error.message, "Enable Banking unreachable (TypeError)");
  assert(!String(error).includes("secret-session"));
  assert(!String(error.stack).includes("secret-session"));
});

Deno.test("non-JSON error bodies are tolerated", async () => {
  const provider = new EnableBankingProvider({
    applicationId: "app",
    privateKeyPem: pem,
    fetch: (() => Promise.resolve(new Response("<html>", { status: 502 }))) as typeof fetch,
  });
  const error = await assertRejects(() => provider.listInstitutions("FR"), BankProviderError);
  assert(error.code === "unavailable");
});

Deno.test("merchantCategoryCode keeps four-digit codes only", () => {
  assertEquals(merchantCategoryCode(" 5411 "), "5411");
  assertEquals(merchantCategoryCode("541"), null);
  assertEquals(merchantCategoryCode("ABCD"), null);
  assertEquals(merchantCategoryCode(null), null);
  assertEquals(merchantCategoryCode(undefined), null);
});

Deno.test("joinCode joins the parts the bank gives", () => {
  assertEquals(joinCode({ code: "PMNT", sub_code: "ICDT" }), "PMNT-ICDT");
  assertEquals(joinCode({ sub_code: "ICDT" }), "ICDT");
  assertEquals(joinCode({ code: " ", sub_code: null }), null);
  assertEquals(joinCode(null), null);
});

Deno.test("filledPaths lists the filled leaves without their values", () => {
  assertEquals(
    filledPaths({ a: { b: "x", c: " " }, d: ["y", null], e: null, f: 0, g: [] }),
    ["a.b", "d[]", "f"],
  );
});
