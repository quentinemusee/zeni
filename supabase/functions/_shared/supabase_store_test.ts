import { assertEquals } from "jsr:@std/assert@1";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2.120.0";
import { SupabaseSyncStore } from "./supabase_store.ts";

type Row = Record<string, unknown>;

/** A table of the database, with the few filters that the store asks for. */
class FakeQuery {
  #rows: Row[];

  constructor(rows: Row[]) {
    this.#rows = rows;
  }

  select(_columns: string) {
    return this;
  }
  eq(column: string, value: unknown) {
    return new FakeQuery(this.#rows.filter((row) => row[column] === value));
  }
  is(column: string, value: null) {
    return new FakeQuery(this.#rows.filter((row) => (row[column] ?? null) === value));
  }
  order(column: string, options: { ascending: boolean }) {
    const sorted = this.#rows.toSorted((a, b) =>
      String(a[column]).localeCompare(String(b[column]))
    );
    return new FakeQuery(options.ascending ? sorted : sorted.reverse());
  }
  limit(count: number) {
    return new FakeQuery(this.#rows.slice(0, count));
  }
  maybeSingle() {
    return Promise.resolve({ data: this.#rows[0] ?? null, error: null });
  }
}

function storeOf(transactions: Row[]): SupabaseSyncStore {
  const db = { from: (_table: string) => new FakeQuery(transactions) };
  return new SupabaseSyncStore(db as unknown as SupabaseClient);
}

function row(bookedAt: string, overrides: Row = {}): Row {
  return {
    account_id: "acc-1",
    status: "booked",
    booked_at: bookedAt,
    import_id: null,
    ...overrides,
  };
}

Deno.test("the latest booked day is the one of the bank, not of a file", async () => {
  const store = storeOf([
    row("2026-11-20"),
    row("2026-11-30"),
    row("2026-12-02", { status: "pending" }),
    row("2026-12-03", { account_id: "acc-2" }),
    row("2026-12-01", { import_id: "import-1" }),
    row("2026-12-15", { import_id: "import-1" }),
  ]);
  assertEquals(await store.lastBookedAt("acc-1"), "2026-11-30");
});

Deno.test("an account that only has the lines of a file asks the bank for everything", async () => {
  const store = storeOf([row("2026-12-15", { import_id: "import-1" })]);
  assertEquals(await store.lastBookedAt("acc-1"), null);
});
