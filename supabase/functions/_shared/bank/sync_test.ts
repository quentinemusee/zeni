import { assertEquals, assertNotEquals, assertRejects } from "jsr:@std/assert@1";
import {
  type BankDataProvider,
  BankProviderError,
  type BankTransaction,
  type SessionState,
} from "./provider.ts";
import {
  addDays,
  mapConcurrent,
  type StoredTransaction,
  syncConnection,
  SyncLimitError,
  type SyncStore,
  toStoredTransactions,
} from "./sync.ts";

const NOW = new Date("2026-12-12T04:00:00Z");
const FUTURE = new Date("2027-06-01T00:00:00Z");

function tx(overrides: Partial<BankTransaction> = {}): BankTransaction {
  return {
    providerTxId: null,
    bookedAt: "2026-12-01",
    valueAt: null,
    amountCents: -350,
    currency: "EUR",
    rawLabel: "CB CAFE",
    counterparty: null,
    status: "booked",
    merchantCategoryCode: null,
    bankTransactionCode: null,
    proprietaryCode: null,
    ...overrides,
  };
}

class FakeStore implements SyncStore {
  finished: Parameters<SyncStore["finishSync"]>[1][] = [];
  balances = new Map<string, number>();
  currencies = new Map<string, string | null>();
  expected = new Map<string, number | null>();
  learntCurrencies = new Map<string, string>();
  ingested: { accountId: string; since: string | null; count: number }[] = [];
  limitReached = false;
  lastBooked: string | null = null;
  identified = true;
  ibans: { uid: string; iban: string }[] = [];
  backfillNeeded = new Set<string>();
  backfilled: string[] = [];

  beginSync(): Promise<string> {
    if (this.limitReached) return Promise.reject(new SyncLimitError());
    return Promise.resolve("run-1");
  }
  finishSync(_runId: string, outcome: Parameters<SyncStore["finishSync"]>[1]) {
    this.finished.push(outcome);
    return Promise.resolve();
  }
  sessionId() {
    return Promise.resolve("sess-1");
  }
  accounts() {
    return Promise.resolve([
      { id: "acc-1", uid: "uid-1", name: "Courant", identified: this.identified },
      { id: "acc-2", uid: "uid-2", name: "Livret", identified: true },
    ]);
  }
  setIban(_connectionId: string, uid: string, iban: string) {
    this.ibans.push({ uid, iban });
    return Promise.resolve();
  }
  lastBookedAt() {
    return Promise.resolve(this.lastBooked);
  }
  setBalance(
    accountId: string,
    balance: { cents: number; currency: string | null; expectedCents: number | null },
  ) {
    this.balances.set(accountId, balance.cents);
    this.expected.set(accountId, balance.expectedCents);
    this.currencies.set(accountId, balance.currency);
    return Promise.resolve();
  }
  setCurrency(accountId: string, currency: string) {
    this.learntCurrencies.set(accountId, currency);
    return Promise.resolve();
  }
  ingestTransactions(accountId: string, since: string | null, txs: StoredTransaction[]) {
    this.ingested.push({ accountId, since, count: txs.length });
    return Promise.resolve(txs.length);
  }
  remittanceBackfillNeeded(accountId: string) {
    return Promise.resolve(this.backfillNeeded.has(accountId));
  }
  remittanceBackfillDone(accountId: string) {
    this.backfilled.push(accountId);
    return Promise.resolve();
  }
}

function fakeProvider(
  options: {
    state?: SessionState;
    failUid?: { uid: string; error: Error };
    sinceSeen?: (string | null)[];
    /** Balances in this currency; none at all when null. */
    balanceCurrency?: string | null;
    txCurrencies?: string[];
    /** PSU headers seen by each fetch (undefined when none). */
    psuSeen?: (string | undefined)[];
    rejectPsu?: boolean;
    ibanFails?: boolean;
    /** Error of the fetches of the whole history (since null). */
    historyError?: Error;
  } = {},
): BankDataProvider {
  return {
    id: "fake",
    listInstitutions: () => Promise.resolve([]),
    startAuthorization: () => Promise.resolve({ url: "", mark: null }),
    sessionMark: () => Promise.resolve(null),
    completeAuthorization: () => Promise.reject(new Error("unused")),
    revoke: () => Promise.resolve(),
    consentExpiry: () => Promise.resolve({ state: options.state ?? "active", expiresAt: FUTURE }),
    fetchBalances: (uid, psu) => {
      options.psuSeen?.push(psu?.["Psu-Ip-Address"]);
      if (options.rejectPsu && psu !== undefined) {
        return Promise.reject(new BankProviderError("psu_headers_missing", "x"));
      }
      if (options.failUid?.uid === uid) return Promise.reject(options.failUid.error);
      if (options.balanceCurrency === null) return Promise.resolve([]);
      const currency = options.balanceCurrency ?? "EUR";
      return Promise.resolve([
        { type: "ITAV", cents: 1, currency, at: null },
        { type: "CLBD", cents: uid === "uid-1" ? 150000 : 800000, currency, at: null },
        { type: "XPCD", cents: uid === "uid-1" ? 140000 : 800000, currency, at: null },
      ]);
    },
    accountIban: (uid) => {
      if (options.ibanFails) return Promise.reject(new Error("boom"));
      return Promise.resolve(uid === "uid-1" ? "FR7630006000011234567890189" : null);
    },
    fetchTransactions: (_uid, query) => {
      options.sinceSeen?.push(query.since);
      if (query.since === null && options.historyError) {
        return Promise.reject(options.historyError);
      }
      const [first, second] = options.txCurrencies ?? ["EUR", "EUR"];
      return Promise.resolve([
        tx({ currency: first }),
        tx({ status: "pending", bookedAt: "2026-12-11", currency: second }),
      ]);
    },
  };
}

const connection = { id: "conn-1", consentExpiresAt: FUTURE };

Deno.test("a sync stores balances and transactions and reports them", async () => {
  const store = new FakeStore();
  const sinceSeen: (string | null)[] = [];
  const outcome = await syncConnection(
    store,
    fakeProvider({ sinceSeen }),
    connection,
    "link",
    NOW,
    new Map([["uid-2", { cash_account_type: "SVGS" }]]),
  );
  assertEquals(outcome, "ok");
  assertEquals(store.balances.get("acc-1"), 150000);
  assertEquals(store.currencies.get("acc-1"), "EUR");
  assertEquals(store.expected.get("acc-1"), 140000);
  assertEquals(store.balances.get("acc-2"), 800000);
  assertEquals(sinceSeen, [null, null]);
  assertEquals(store.ingested.map((entry) => entry.count), [2, 2]);
  const [finished] = store.finished;
  assertEquals(finished.succeeded, true);
  assertEquals(finished.connectionStatus, null);
  const report = finished.report as { accounts: Record<string, unknown>[] };
  assertEquals(report.accounts[0], {
    name: "Courant",
    balance_types: ["ITAV", "CLBD", "XPCD"],
    chosen_balance: "CLBD",
    attended: false,
    identified: true,
    currency: "EUR",
    transactions: 2,
    inserted: 2,
    pending: 1,
    with_bank_id: 0,
    with_mcc: 0,
    with_bank_code: 0,
    with_proprietary_code: 0,
    filled_fields: {},
    remittance_lines: { "0": 2 },
    oldest: "2026-12-01",
    newest: "2026-12-11",
    error: null,
  });
  assertEquals(report.accounts[1].details, { cash_account_type: "SVGS" });
});

Deno.test("an account without currency takes the one of its transactions", async () => {
  const store = new FakeStore();
  await syncConnection(store, fakeProvider({ balanceCurrency: "XXX" }), connection, "link", NOW);
  assertEquals(store.currencies.get("acc-1"), "EUR");
});

Deno.test("without a balance, the currency is learnt from the transactions", async () => {
  const store = new FakeStore();
  await syncConnection(store, fakeProvider({ balanceCurrency: null }), connection, "link", NOW);
  assertEquals(store.balances.size, 0);
  assertEquals(store.learntCurrencies.get("acc-1"), "EUR");
});

Deno.test("the currency stays unknown when the amounts disagree", async () => {
  const store = new FakeStore();
  await syncConnection(
    store,
    fakeProvider({ balanceCurrency: "XXX", txCurrencies: ["EUR", "USD"] }),
    connection,
    "link",
    NOW,
  );
  assertEquals(store.currencies.get("acc-1"), null);
  assertEquals(store.learntCurrencies.size, 0);
});

Deno.test("a sync started by the user sends its PSU headers", async () => {
  const store = new FakeStore();
  const psuSeen: (string | undefined)[] = [];
  await syncConnection(
    store,
    fakeProvider({ psuSeen }),
    connection,
    "manual",
    NOW,
    new Map(),
    { "Psu-Ip-Address": "203.0.113.7" },
  );
  assertEquals(psuSeen, ["203.0.113.7", "203.0.113.7"]);
  const report = store.finished[0].report as { accounts: { attended: boolean }[] };
  assertEquals(report.accounts[0].attended, true);
});

Deno.test("missing PSU headers fall back to an unattended fetch", async () => {
  const store = new FakeStore();
  const psuSeen: (string | undefined)[] = [];
  const outcome = await syncConnection(
    store,
    fakeProvider({ psuSeen, rejectPsu: true }),
    connection,
    "manual",
    NOW,
    new Map(),
    { "Psu-Ip-Address": "203.0.113.7" },
  );
  assertEquals(outcome, "ok");
  // Each of the two accounts tries with the headers, then without; the
  // accounts run concurrently, so only the counts are fixed.
  assertEquals(psuSeen.filter((ip) => ip === "203.0.113.7").length, 2);
  assertEquals(psuSeen.filter((ip) => ip === undefined).length, 2);
  const report = store.finished[0].report as { accounts: { attended: boolean }[] };
  assertEquals(report.accounts[0].attended, false);
});

Deno.test("incremental syncs overlap the latest booked day", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  const sinceSeen: (string | null)[] = [];
  await syncConnection(store, fakeProvider({ sinceSeen }), connection, "scheduled", NOW);
  assertEquals(sinceSeen[0], "2026-11-25");
  assertEquals(store.ingested[0].since, "2026-11-25");
});

const PSU = { "Psu-Ip-Address": "203.0.113.7" };

type BackfillReport = { accounts: { backfill?: string; error: string | null }[] };

Deno.test("an account missing remittance lines fetches its history once", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  store.backfillNeeded.add("acc-1");
  const sinceSeen: (string | null)[] = [];
  await syncConnection(
    store,
    fakeProvider({ sinceSeen }),
    connection,
    "manual",
    NOW,
    new Map(),
    PSU,
  );
  assertEquals(sinceSeen.sort(), ["2026-11-25", null].sort());
  assertEquals(
    store.ingested.find((item) => item.accountId === "acc-1")?.since,
    null,
  );
  assertEquals(
    store.ingested.find((item) => item.accountId === "acc-2")?.since,
    "2026-11-25",
  );
  assertEquals(store.backfilled, ["acc-1"]);
  const report = store.finished[0].report as BackfillReport;
  assertEquals(report.accounts.map((account) => account.backfill), ["done", undefined]);
});

Deno.test("the history is never fetched without the user", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  store.backfillNeeded.add("acc-1");
  const sinceSeen: (string | null)[] = [];
  await syncConnection(store, fakeProvider({ sinceSeen }), connection, "scheduled", NOW);
  assertEquals(sinceSeen, ["2026-11-25", "2026-11-25"]);
  assertEquals(store.backfilled, []);
});

Deno.test("a bank refusing the history falls back to the last days", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  store.backfillNeeded.add("acc-1");
  const sinceSeen: (string | null)[] = [];
  const outcome = await syncConnection(
    store,
    fakeProvider({
      sinceSeen,
      historyError: new BankProviderError("invalid_request", "too old"),
    }),
    connection,
    "manual",
    NOW,
    new Map(),
    PSU,
  );
  assertEquals(outcome, "ok");
  assertEquals(store.ingested.map((item) => item.since), ["2026-11-25", "2026-11-25"]);
  assertEquals(store.backfilled, ["acc-1"]);
  const report = store.finished[0].report as BackfillReport;
  assertEquals(report.accounts[0].backfill, "invalid_request");
  assertEquals(report.accounts[0].error, null);
});

Deno.test("a busy bank is asked for the history again next time", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  store.backfillNeeded.add("acc-1");
  await syncConnection(
    store,
    fakeProvider({ historyError: new BankProviderError("rate_limited", "busy") }),
    connection,
    "manual",
    NOW,
    new Map(),
    PSU,
  );
  assertEquals(store.backfilled, []);
  assertEquals(store.ingested.length, 2);
});

Deno.test("an unexpected error during the history fetch fails the account", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  store.backfillNeeded.add("acc-1");
  await syncConnection(
    store,
    fakeProvider({ historyError: new Error("boom") }),
    connection,
    "manual",
    NOW,
    new Map(),
    PSU,
  );
  const report = store.finished[0].report as BackfillReport;
  assertEquals(report.accounts[0].error, "unexpected");
  assertEquals(store.backfilled, []);
});

Deno.test("an expired session during the history fetch ends the run", async () => {
  const store = new FakeStore();
  store.lastBooked = "2026-12-05";
  store.backfillNeeded.add("acc-1");
  const outcome = await syncConnection(
    store,
    fakeProvider({ historyError: new BankProviderError("session_expired", "gone") }),
    connection,
    "manual",
    NOW,
    new Map(),
    PSU,
  );
  assertEquals(outcome, "expired");
});

Deno.test("an expired consent is detected without calling the bank", async () => {
  const store = new FakeStore();
  const outcome = await syncConnection(
    store,
    fakeProvider(),
    { id: "conn-1", consentExpiresAt: new Date("2026-12-01T00:00:00Z") },
    "manual",
    NOW,
  );
  assertEquals(outcome, "expired");
  assertEquals(store.finished[0].connectionStatus, "expired");
  assertEquals(store.balances.size, 0);
});

Deno.test("a session closed at the provider marks the connection", async () => {
  const store = new FakeStore();
  const outcome = await syncConnection(
    store,
    fakeProvider({ state: "revoked" }),
    connection,
    "manual",
    NOW,
  );
  assertEquals(outcome, "expired");
  assertEquals(store.finished[0].connectionStatus, "revoked");
});

Deno.test("one failing account does not fail the others", async () => {
  const store = new FakeStore();
  const outcome = await syncConnection(
    store,
    fakeProvider({ failUid: { uid: "uid-2", error: new BankProviderError("unavailable", "x") } }),
    connection,
    "manual",
    NOW,
  );
  assertEquals(outcome, "ok");
  const report = store.finished[0].report as { accounts: { error: string | null }[] };
  assertEquals(report.accounts.map((account) => account.error), [null, "unavailable"]);
});

Deno.test("all accounts rate limited is reported as such", async () => {
  const store = new FakeStore();
  const provider = fakeProvider();
  provider.fetchBalances = () => Promise.reject(new BankProviderError("rate_limited", "x"));
  assertEquals(await syncConnection(store, provider, connection, "manual", NOW), "rate_limited");
  assertEquals(store.finished[0].succeeded, false);
  assertEquals(store.finished[0].error, "rate_limited");
});

Deno.test("all accounts failing fails the run", async () => {
  const store = new FakeStore();
  const provider = fakeProvider();
  provider.fetchBalances = () => Promise.reject(new Error("boom"));
  assertEquals(await syncConnection(store, provider, connection, "manual", NOW), "failed");
  assertEquals(store.finished[0].error, "unexpected");
});

Deno.test("an expired session during data calls marks the connection", async () => {
  const store = new FakeStore();
  const provider = fakeProvider({
    failUid: { uid: "uid-1", error: new BankProviderError("session_expired", "x") },
  });
  assertEquals(await syncConnection(store, provider, connection, "manual", NOW), "expired");
  assertEquals(store.finished[0].connectionStatus, "expired");
});

Deno.test("a provider outage before the accounts fails the run", async () => {
  const store = new FakeStore();
  const provider = fakeProvider();
  provider.consentExpiry = () => Promise.reject(new BankProviderError("rate_limited", "x"));
  assertEquals(await syncConnection(store, provider, connection, "manual", NOW), "rate_limited");
  provider.consentExpiry = () => Promise.reject(new BankProviderError("unavailable", "x"));
  assertEquals(await syncConnection(store, provider, connection, "manual", NOW), "failed");
});

Deno.test("the daily limit propagates", async () => {
  const store = new FakeStore();
  store.limitReached = true;
  await assertRejects(
    () => syncConnection(store, fakeProvider(), connection, "manual", NOW),
    SyncLimitError,
  );
});

Deno.test("identical transactions get distinct fingerprints", async () => {
  const stored = await toStoredTransactions("acc-1", [tx(), tx(), tx({ amountCents: -400 })]);
  assertEquals(new Set(stored.map((item) => item.fingerprint)).size, 3);
  const again = await toStoredTransactions("acc-1", [tx(), tx()]);
  assertEquals(again[0].fingerprint, stored[0].fingerprint);
  assertEquals(again[1].fingerprint, stored[1].fingerprint);
  const otherAccount = await toStoredTransactions("acc-2", [tx()]);
  assertNotEquals(otherAccount[0].fingerprint, stored[0].fingerprint);
});

Deno.test("remittance lines are stored apart, null when none", async () => {
  const stored = await toStoredTransactions("acc-1", [
    tx({ remittanceLines: ["CB CAFE", "PARIS"] }),
    tx({ remittanceLines: [] }),
    tx(),
  ]);
  assertEquals(stored.map((item) => item.remittance_lines), [["CB CAFE", "PARIS"], null, null]);
});

Deno.test("addDays handles month boundaries", () => {
  assertEquals(addDays("2026-03-05", -10), "2026-02-23");
  assertEquals(addDays("2026-12-31", 1), "2027-01-01");
});

Deno.test("mapConcurrent keeps order, bounds concurrency and collects failures", async () => {
  let running = 0;
  let peak = 0;
  const seen: number[] = [];
  const results = await mapConcurrent([0, 1, 2, 3, 4], 2, async (item, index) => {
    running++;
    peak = Math.max(peak, running);
    await new Promise((resolve) => setTimeout(resolve, (5 - item) * 2));
    running--;
    seen[index] = item;
    if (item === 3) throw new Error("boom");
  });
  assertEquals(peak, 2);
  assertEquals(seen, [0, 1, 2, 3, 4]);
  assertEquals(results.map((result) => result.status), [
    "fulfilled",
    "fulfilled",
    "fulfilled",
    "rejected",
    "fulfilled",
  ]);
  assertEquals(await mapConcurrent([], 4, () => Promise.resolve()), []);
});

Deno.test("an account linked without identity gets it when the user is present", async () => {
  const psu = { "Psu-Ip-Address": "1.2.3.4" };
  const store = new FakeStore();
  store.identified = false;
  await syncConnection(store, fakeProvider(), connection, "scheduled", NOW);
  assertEquals(store.ibans, []);
  await syncConnection(store, fakeProvider(), connection, "manual", NOW, new Map(), psu);
  assertEquals(store.ibans, [{ uid: "uid-1", iban: "FR7630006000011234567890189" }]);
  const report = store.finished.at(-1)!.report as { accounts: { identified: boolean }[] };
  assertEquals(report.accounts.map((account) => account.identified), [true, true]);
  // Never logged nor reported: only the store sees the IBAN.
  assertEquals(JSON.stringify(report).includes("FR76"), false);

  const failing = new FakeStore();
  failing.identified = false;
  const outcome = await syncConnection(
    failing,
    fakeProvider({ ibanFails: true }),
    connection,
    "manual",
    NOW,
    new Map(),
    psu,
  );
  assertEquals(outcome, "ok");
  assertEquals(failing.ibans, []);
});
