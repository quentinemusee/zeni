import { assertEquals, assertRejects } from "jsr:@std/assert@1";
import { logsOf } from "../testing.ts";
import { type AccountStore, deleteAccount } from "./delete_account.ts";

/** Records the steps in order; the step named [failing] fails. */
function fakes(failing: string | null = null) {
  const steps: string[] = [];
  const step = (name: string): Promise<void> => {
    steps.push(name);
    return name === failing ? Promise.reject(new Error(`${name} failed`)) : Promise.resolve();
  };
  let sessions = ["session-1", "session-2"];
  const store: AccountStore = {
    async bankSessions(userId) {
      await step(`sessions of ${userId}`);
      return sessions;
    },
    async prepareDeletion(userId) {
      await step(`prepare ${userId}`);
      sessions = [];
    },
    deleteUser: (userId) => step(`delete ${userId}`),
  };
  return { store, steps, revoke: (sessionId: string) => step(`revoke ${sessionId}`) };
}

const ALL_STEPS = [
  "sessions of alice",
  "revoke session-1",
  "revoke session-2",
  "prepare alice",
  "delete alice",
];

Deno.test("consents are closed before the sessions are forgotten, the user goes last", async () => {
  const { store, revoke, steps } = fakes();
  await deleteAccount(store, revoke, "alice");
  assertEquals(steps, ALL_STEPS);
});

Deno.test("a consent that can't be closed does not keep the account", async () => {
  const { store, revoke, steps } = fakes("revoke session-1");
  assertEquals(await logsOf(() => deleteAccount(store, revoke, "alice")), [
    "Could not revoke a session: Error: revoke session-1 failed",
  ]);
  assertEquals(steps, ALL_STEPS);
});

Deno.test("nor does a bank that never answers", async () => {
  const { store, steps } = fakes();
  const revoke = () => new Promise<void>(() => {});
  assertEquals(await logsOf(() => deleteAccount(store, revoke, "alice", 5)), [
    "Could not revoke a session: Error: timed out",
    "Could not revoke a session: Error: timed out",
  ]);
  assertEquals(steps, ["sessions of alice", "prepare alice", "delete alice"]);
});

Deno.test("the user stays when their data is not ready to go", async () => {
  const { store, revoke, steps } = fakes("prepare alice");
  await assertRejects(() => deleteAccount(store, revoke, "alice"), Error, "prepare alice failed");
  assertEquals(steps, ALL_STEPS.slice(0, -1));
});

Deno.test("an interrupted deletion can be asked again", async () => {
  const { store, revoke, steps } = fakes("delete alice");
  await assertRejects(() => deleteAccount(store, revoke, "alice"), Error, "delete alice failed");
  steps.length = 0;
  store.deleteUser = () => Promise.resolve();
  await deleteAccount(store, revoke, "alice");
  assertEquals(steps, ["sessions of alice", "prepare alice"]);
});
